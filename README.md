# 🏦 KipuBank

**KipuBank** es un smart contract de **bóvedas personales de ETH** con límites de seguridad:  
- **Capacidad global** de depósitos (`bankCap`) definida al desplegar.  
- **Tope máximo por transacción de retiro** (`withdrawCap`) definido al desplegar.  
- Contabilidad explícita, eventos, errores personalizados y patrón **Checks–Effects–Interactions (CEI)**.

> Este contrato está documentado con **NatSpec** (funciones, eventos, errores y variables relevantes).

---

## ✨ Características

- 🔐 **Bóveda por usuario**: cada address tiene su saldo propio en el contrato.  
- 🧱 **Límite por transacción**: `withdrawCap` (inmutable).  
- 🌍 **Límite global**: `bankCap` (inmutable), rechaza depósitos que lo superen.  
- 🧮 **Contabilidad explícita**: suma contable de saldos independiente del `address(this).balance`.  
- 🧾 **Eventos**: `Deposited` y `Withdrawn` en operaciones exitosas.  
- 📈 **Métricas**: contadores globales y por address (depósitos/retiros).  
- 🛡️ **Seguridad**: errores personalizados, CEI, `nonReentrant` en retiros, rechazo de ETH directo (`receive/fallback` revierten), envío nativo con `call`.

---

## 📦 Contrato

**Nombre:** `KipuBank`  
**Lenguaje:** Solidity `^0.8.24`  
**Licencia:** MIT

### Principales variables / mappings
- `immutable uint256 bankCap` — capacidad global (wei).  
- `immutable uint256 withdrawCap` — tope por retiro (wei).  
- `mapping(address => uint256) _balances` — saldo por usuario.  
- `uint256 _accountedTotal` — suma contable de los saldos.  
- Contadores: `totalDepositCount`, `totalWithdrawalCount`, `depositCountOf`, `withdrawalCountOf`.

### Eventos
- `event Deposited(address indexed account, uint256 amount, uint256 newBalance);`  
- `event Withdrawn(address indexed account, uint256 amount, uint256 newBalance);`

### Errores personalizados (muestras)
- `ZeroAmount()`  
- `DepositCapExceeded(uint256 remaining, uint256 attempted)`  
- `WithdrawCapExceeded(uint256 cap, uint256 attempted)`  
- `InsufficientBalance(uint256 current, uint256 attempted)`  
- `DirectETHNotAllowed()`  
- `TransferFailed()`  
- `Reentrancy()`

### API (resumen)
- `constructor(uint256 bankCap_, uint256 withdrawCap_)`  
- `external payable deposit()`  
- `external nonReentrant withdraw(uint256 amount)`  
- `external view balanceOf(address account) returns (uint256)`  
- `external view accountedTotal() returns (uint256)`  
- `receive() external payable` → **revert**  
- `fallback() external payable` → **revert**

---

## 🚀 Despliegue

> **Importante:** el **constructor no es `payable`**. Al desplegar, asegurate de que el campo **Value = 0**.

### Remix

1. Abrí [Remix](https://remix.ethereum.org/), crea `contracts/KipuBank.sol` y pegá el contrato.  
2. **Compile** con versión `0.8.24` (optimizations on).  
3. **Deploy** (Deploy & Run):
   - **Environment**: Remix VM / Injected (MetaMask) testnet (Sepolia/Holesky).  
   - **Value**: `0` (muy importante).  
   - **Constructor args** (en **wei**):
     - `bankCap_` (ej. `100000000000000000000` = **100 ether**)  
     - `withdrawCap_` (ej. `1000000000000000000` = **1 ether**)  
   - Click **Deploy**.


## 💻 Interacción

### Remix (manual)

1. **Depositar**  
   - En `Value`, coloca el monto (p. ej. `0.5 ether`).  
   - Ejecuta `deposit()` → debería emitir `Deposited` y actualizar saldos.

2. **Retirar**  
   - Llama `withdraw(amount)` con `amount ≤ min(balance, withdrawCap)`.  
   - Si el envío nativo falla, se revierte con `TransferFailed()`.

3. **Lecturas (`view`)**  
   - `balanceOf(<address>)`  
   - `accountedTotal()`  
   - Contadores: `totalDepositCount()`, `depositCountOf(<address>)`, etc.

> **Nota:** Enviar ETH directo al contrato (Low-level interactions) **revierte** con `DirectETHNotAllowed()`. Todos los depósitos deben pasar por `deposit()` para respetar `bankCap`.

### Ethers.js (script de ejemplo)

```js
import { ethers } from "ethers";

const provider = new ethers.JsonRpcProvider(process.env.SEPOLIA_RPC_URL);
const wallet = new ethers.Wallet(process.env.PRIVATE_KEY, provider);
const kb = new ethers.Contract(KIPU_BANK_ADDRESS, KIPU_BANK_ABI, wallet);

// Depositar 0.1 ETH
await (await kb.deposit({ value: ethers.parseEther("0.1") })).wait();

// Ver saldo
const bal = await kb.balanceOf(await wallet.getAddress());
console.log("Mi saldo:", ethers.formatEther(bal));

// Retirar 0.05 ETH (si withdrawCap >= 0.05)
await (await kb.withdraw(ethers.parseEther("0.05"))).wait();
```

---

## 🧪 Comportamientos esperados / Errores comunes

- **Deploy revierte**: probablemente pusiste **Value > 0** al desplegar (el constructor no es `payable`).  
- **`DepositCapExceeded`**: `msg.value` supera la capacidad restante (`bankCap - accountedTotal`).  
- **`WithdrawCapExceeded`**: `amount` supera `withdrawCap`.  
- **`InsufficientBalance`**: intentaste retirar más que tu saldo.  
- **`ZeroAmount`**: depósito sin value o retiro con `amount = 0`.  
- **`DirectETHNotAllowed`**: enviaste ETH a la dirección del contrato sin usar `deposit()`.

---

## 🔒 Seguridad y diseño

- **CEI**: en `withdraw()`, validamos → actualizamos estado → **al final** interactuamos (`call`).  
- **`nonReentrant`** en retiros (refuerzo de CEI).  
- **Contabilidad explícita** (`_accountedTotal`) para que ETH “forzado” (p. ej. `selfdestruct`) **no rompa** la lógica de capacidad.  
- **Errores personalizados**: claros y más baratos que strings.  
- **`receive/fallback`** revierten: toda entrada de ETH pasa por `deposit()`.

---

## 🧾 Dirección y verificación

- **Dirección del contrato (Sepolia testnet):**0x5e6AD5Fe713C15E4FB482468b2361FD57de64793 
- **Código verificado:** _[https://sepolia.etherscan.io/address/0x28109450F21dA5e4EeeeE1e4317d623C259a07F6]_ 

---

## 📜 Licencia

MIT — ver `LICENSE`.
