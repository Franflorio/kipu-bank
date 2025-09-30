// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title KipuBank v0
/// @author Franflorio
/// @notice Permite depositar y retirar ETH de una bóveda personal con límites seguros.
/// @dev Aplica CEI (checks-effects-interactions), nonReentrant en retiros y errores personalizados.
contract KipuBank {
    // ========= Constantes & Inmutables =========

    /// @notice Nombre legible del contrato.
    string public constant NAME = "KipuBank";

    /// @notice Capacidad global de depósitos (suma contable de todos los saldos).
    /// @dev Se fija en el despliegue y no puede cambiar.
    uint256 public immutable bankCap;

    /// @notice Umbral máximo permitido por transacción de retiro.
    /// @dev Se fija en el despliegue y no puede cambiar.
    uint256 public immutable withdrawCap;

    // ========= Estado =========

    /// @notice Saldos por usuario (bóveda personal).
    mapping(address => uint256) private _balances;

    /// @notice Suma contable de todos los saldos.
    uint256 private _accountedTotal;

    /// @notice Contador global de depósitos exitosos.
    uint96 public totalDepositCount;

    /// @notice Contador global de retiros exitosos.
    uint96 public totalWithdrawalCount;

    /// @notice Contador de depósitos por address.
    mapping(address => uint96) public depositCountOf;

    /// @notice Contador de retiros por address.
    mapping(address => uint96) public withdrawalCountOf;

    /// @dev Flag de reentrada simple.
    bool private _entered;

    // ========= Tipos de Datos =========

    /// @notice Tipo de operación para eventos
    enum OperationType { DEPOSIT, WITHDRAW }

    // ========= Errores personalizados =========

    /// @notice El monto no puede ser cero.
    error ZeroAmount();

    /// @notice Intento de depositar que excede la capacidad restante.
    /// @param remaining Capacidad remanente disponible.
    /// @param attempted Monto intentado.
    error DepositCapExceeded(uint256 remaining, uint256 attempted);

    /// @notice Intento de retiro que excede el tope por transacción.
    /// @param cap Límite por transacción.
    /// @param attempted Monto intentado.
    error WithdrawCapExceeded(uint256 cap, uint256 attempted);

    /// @notice Intento de retiro mayor al saldo disponible.
    /// @param current Saldo actual.
    /// @param attempted Monto intentado.
    error InsufficientBalance(uint256 current, uint256 attempted);

    /// @notice Falló la transferencia nativa.
    error TransferFailed();

    /// @notice Se rechazó ETH enviado sin usar la función de depósito.
    error DirectETHNotAllowed();

    /// @notice Protección básica contra reentrancia.
    error Reentrancy();

    /// @notice Caps inválidos en constructor
    error InvalidCaps(uint256 bankCap_, uint256 withdrawCap_);

    /// @notice Address inválido
    error InvalidAddress(address addr);
    
    // ========= Eventos =========

    /// @notice Depósito exitoso.
    /// @param account Usuario que depositó.
    /// @param amount Monto depositado.
    /// @param newBalance Nuevo saldo del usuario.
    event Deposited(address indexed account, uint256 amount, uint256 newBalance);

    /// @notice Retiro exitoso.
    /// @param account Usuario que retiró.
    /// @param amount Monto retirado.
    /// @param newBalance Nuevo saldo del usuario.
    event Withdrawn(address indexed account, uint256 amount, uint256 newBalance);

   /// @notice Evento compacto para tracking de operaciones
    event Operation(
        address indexed account,
        uint256 amount,
        uint256 balance,
        OperationType indexed opType
    );

    // ========= Constructor =========

    // ========= Constructor =========
    /// @param bankCap_ Capacidad global (suma de saldos) en wei
    /// @param withdrawCap_ Tope máximo por transacción de retiro en wei
    /// @dev Valida que withdrawCap_ <= bankCap_ para prevenir inconsistencias
    /// @custom:error ZeroAmount si algún cap es 0
    /// @custom:error InvalidCaps si withdrawCap_ > bankCap_
    constructor(uint256 bankCap_, uint256 withdrawCap_) {
        if (withdrawCap_ > bankCap_) revert InvalidCaps(bankCap_, withdrawCap_);
        if (bankCap_ == 0 || withdrawCap_ == 0) revert ZeroAmount();
        bankCap = bankCap_;
        withdrawCap = withdrawCap_;
    }

    // ========= Modificadores =========

    /// @dev Non-reentrant minimalista (no usar en combos complejos).
    modifier nonReentrant() {
        if (_entered) revert Reentrancy();
        _entered = true;
        _;
        _entered = false;
    }

    // ========= Funciones principales =========

    /// @notice Deposita ETH en tu bóveda personal
    /// @dev Acepta solo montos > 0 y respeta la capacidad global disponible
    function deposit() external payable {
        uint256 amount = msg.value;
        if (amount == 0) revert ZeroAmount();

        uint256 remaining = bankCap - _accountedTotal;
        if (amount > remaining) revert DepositCapExceeded(remaining, amount);

        // Efectos (STATE)
        _balances[msg.sender] += amount;
        _accountedTotal += amount;
        unchecked {
            totalDepositCount += 1;
            depositCountOf[msg.sender] += 1;
        }

        emit Deposited(msg.sender, amount, _balances[msg.sender]);
        emit Operation(
            msg.sender,
            amount,
            _balances[msg.sender],
            OperationType.DEPOSIT
        );
    }

    /// @notice Retira ETH de tu bóveda personal.
    /// @param amount Monto a retirar en wei.
    /// @dev CEI + nonReentrant. Usa `call` para transferencias seguras.
    /// @custom:error ZeroAmount si `amount` es 0.
    /// @custom:error WithdrawCapExceeded si `amount` > `withdrawCap`.
    /// @custom:error InsufficientBalance si el saldo es menor a `amount`.
    /// @custom:error TransferFailed si el envío nativo falla.
    /// @custom:event Withdrawn
    function withdraw(uint256 amount) external nonReentrant {
        if (amount == 0) revert ZeroAmount();
        if (amount > withdrawCap) revert WithdrawCapExceeded(withdrawCap, amount);

        uint256 bal = _balances[msg.sender];
        if (bal < amount) revert InsufficientBalance(bal, amount);

        // Efectos (STATE)
        _balances[msg.sender] = bal - amount;
        _accountedTotal -= amount;
        unchecked {
            totalWithdrawalCount += 1;
            withdrawalCountOf[msg.sender] += 1;
        }

        // Interacción (externa)
        _safeTransferETH(payable(msg.sender), amount);

        emit Withdrawn(msg.sender, amount, _balances[msg.sender]);
        emit Operation(
            msg.sender,
            amount,
            _balances[msg.sender],
            OperationType.WITHDRAW
        );
    }

    // ========= Lecturas (view) =========

    /// @notice Devuelve el saldo de la bóveda de `account`.
        function balanceOf(address account) external view returns (uint256) {
        return _balances[account];
    }

    /// @notice Devuelve la suma contable de saldos (afecta `bankCap`).
    function accountedTotal() external view returns (uint256) {
        return _accountedTotal;
    }

    // ========= Interna/Privada =========

    /// @dev Envía ETH usando `call`, revierte en fallo.
    function _safeTransferETH(address payable to, uint256 amount) private {
        (bool ok, ) = to.call{value: amount}("");
        if (!ok) revert TransferFailed();
    }

    // ========= Defensas (rechazo de ETH directo) =========

    /// @notice Rechaza ETH enviado sin función (protege la contabilidad de `bankCap`).
    receive() external payable {
        revert DirectETHNotAllowed();
    }

    /// @notice Rechaza selectores desconocidos y ETH con datos.
    fallback() external payable {
        revert DirectETHNotAllowed();
    }
}
