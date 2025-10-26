# 🏦 KipuBank V2

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

---

> **Nota de Versión:** Esta es la **V2** del proyecto KipuBank, una evolución significativa de la [**versión V1**](https://github.com/Tarrigo/KipuBank). Esta versión introduce soporte multi-token (ETH y ERC-20), un límite de depósitos basado en USD utilizando oráculos de Chainlink, control de acceso administrativo y cálculos de precisión mejorados.

---

## 📘 Descripción

**KipuBank V2** es un contrato inteligente evolucionado que funciona como una bóveda multi-activo (ETH y tokens ERC-20 compatibles) para cada usuario. Amplía la funcionalidad del KipuBank original, incorporando características avanzadas para acercarlo a un estándar de producción, manteniendo las mejores prácticas de seguridad y eficiencia en Solidity.

### ✨ Mejoras Principales (V2 vs V1)

* **Soporte Multi-Token:** Ahora acepta depósitos y permite retiros tanto de ETH nativo como de tokens ERC-20 configurados por el administrador.
* **Límite Global en USD:** El límite total de depósitos (`BANK_CAP_USD`) se define y controla en dólares estadounidenses (USD), utilizando **Chainlink Data Feeds** para obtener precios en tiempo real.
* **Contabilidad Multi-Activo:** Utiliza un mapping anidado para rastrear los saldos individuales de cada usuario para cada token diferente.
* **Control de Acceso:** Implementa el patrón `Ownable` de OpenZeppelin. Solo el propietario del contrato puede agregar nuevos tokens ERC-20 soportados y sus respectivos oráculos.
* **Conversión de Decimales Precisa:** Maneja activos con diferentes decimales (ETH con 18, USDC con 6, etc.) y normaliza los valores a un estándar interno de 6 decimales (USDC) para la contabilidad del límite en USD, utilizando `Math.mulDiv` de OpenZeppelin para prevenir overflows.
* **Métricas Mejoradas:** Introduce el concepto de **Total Value Locked (TVL)** en USD (`totalValueLockedUSD`) y una función `getBankStats()` más completa.
* **Seguridad Reforzada:** Mantiene el patrón Checks-Effects-Interactions, usa `SafeERC20`, `_safeSend` para ETH, `receive`/`fallback` con revert, y cálculos seguros.

---

## 🚀 Despliegue

* **Red:** Sepolia Testnet
* **Compilador:** Solidity `^0.8.26` (Verificado con `v0.8.30+commit.73712a01`)
* **Dirección del Contrato:**
    [`0x1D37a415e21C45b691AFC2b797BF22d93395e638`](https://sepolia.etherscan.io/address/0x1D37a415e21C45b691AFC2b797BF22d93395e638)
* **Verificación:**
    * 🔗 **Ver en Etherscan:** [`sepolia.etherscan.io`](https://sepolia.etherscan.io/address/0x1D37a415e21C45b691AFC2b797BF22d93395e638#code)
    * 🔗 **Ver en Sourcify:** [`repo.sourcify.dev`](https://repo.sourcify.dev/11155111/0x1D37a415e21C45b691AFC2b797BF22d93395e638/)
    * 🔗 **Ver en Routescan:** [`testnet.routescan.io`](https://testnet.routescan.io/address/0x1D37a415e21C45b691AFC2b797BF22d93395e638/contract/11155111/code)
* **Parámetros del Constructor (Usados en despliegue):**
    * `_bankCapUSD (uint256)`: `10000000000` (Equivalente a $10,000 USD con 6 decimales).
    * `_ethUsdOracle (address)`: `0x694AA1769357215DE4FAC081bf1f309aDC325306` (Oráculo ETH/USD en Sepolia).

---

## 🔧 Cómo Desplegar Nuevamente (Usando Remix)

1.  **Preparar Entorno:**
    * Abrir [Remix IDE](https://remix.ethereum.org/).
    * Crear un archivo `KipuBankV2.sol` en la carpeta `/src`.
    * Pegar el código fuente. Remix instalará automáticamente las dependencias (`@openzeppelin`, `@chainlink`).
2.  **Compilar:**
    * Ir a la pestaña "Solidity Compiler".
    * Seleccionar el compilador `0.8.26` o superior (compatible, ej. `0.8.30`).
    * Compilar `KipuBankV2.sol`.
3.  **Desplegar:**
    * Ir a la pestaña “Deploy & Run Transactions”.
    * Seleccionar `Injected Provider - MetaMask` y conectar a la red **Sepolia**.
    * Asegurarse de que el contrato `KipuBankV2` esté seleccionado.
    * Ingresar los parámetros del constructor:
        * `_bankCapUSD`: Límite en USD con 6 decimales (ej: `10000000000` para $10k).
        * `_ethUsdOracle`: La dirección del oráculo ETH/USD para Sepolia (ej: `0x694AA1769357215DE4FAC081bf1f309aDC325306`).
    * Hacer clic en "transact" y confirmar en MetaMask.

---

## 💡 Funcionalidades Principales

| Función                      | Visibilidad         | Descripción                                                                                                |
| :--------------------------- | :------------------ | :--------------------------------------------------------------------------------------------------------- |
| `depositETH()`               | `external payable`  | Deposita ETH nativo. El valor se convierte a USD y se verifica contra el `BANK_CAP_USD`.                |
| `depositERC20(token, amount)`| `external`          | Deposita un token ERC-20 soportado. Requiere `approve()` previo. El valor se convierte a USD.             |
| `withdrawETH(amount)`        | `external`          | Retira ETH nativo del saldo del usuario.                                                                    |
| `withdrawERC20(token, amount)`| `external`          | Retira un token ERC-20 del saldo del usuario.                                                              |
| `addSupportedToken(tk, orcl)`| `external onlyOwner`| **(Admin)** Agrega un nuevo token ERC-20 y su oráculo de precios USD.                                 |
| `getBalance(user, token)`    | `external view`     | Consulta el saldo de un `token` específico para un `user`. Usar `address(0)` para ETH.                 |
| `getBankStats()`             | `external view`     | Devuelve estadísticas clave: `bankCapUSD`, `totalValueLockedUSD`, `remainingCapUSD`.                     |
| `getAmountInUSD(token, amount)`| `public view`       | Convierte una `amount` de un `token` a su valor en USD (con 6 decimales) usando el oráculo asociado. |
| `getOracle(token)`           | `external view`     | Devuelve la dirección del oráculo configurado para un `token`.                                           |
| `owner()`                    | `public view`       | (Heredado de `Ownable`) Devuelve la dirección del propietario del contrato.                           |
| `transferOwnership(newOwner)`| `public onlyOwner`  | (Heredado de `Ownable`) Transfiere la propiedad del contrato a `newOwner`.                         |

---

## 🧠 Ejemplo de Uso Rápido (Remix + Sepolia)

1.  **Conectar:** Asegúrate de que MetaMask esté conectado a **Sepolia**.
2.  **Desplegar:** Sigue las instrucciones de despliegue anteriores. Copia la dirección de tu contrato `KipuBankV2`.
3.  **(Admin) Agregar un Token (Ej: USDC):**
    * Llama a `addSupportedToken`:
        * `_token`: `0x1c7d4b196cb0c7b01d743fbc6116a902379c7a9c` (USDC en Sepolia, minúsculas)
        * `_oracle`: `0xa2f78ab2355fe2f984d808b5cee7fd0a93d5270e` (USDC/USD Oracle en Sepolia, minúsculas)
4.  **Interactuar como Usuario:**
    * **Depositar ETH:**
        * En el campo `Value`, ingresa `0.001` y selecciona `Ether`.
        * Llama a `depositETH()`.
    * **Depositar ERC-20 (Ej: 10 USDC):**
        * **Paso 1 (Approve):** Carga el contrato del token (USDC en `0x1c7...`) usando la interfaz `IERC20Metadata`. Llama a `approve` con `spender` = (dirección de tu KipuBankV2) y `value` = `10000000`.
        * **Paso 2 (Deposit):** Vuelve a tu KipuBankV2. Llama a `depositERC20` con `_token` = (dirección USDC) y `_amount` = `10000000`.
    * **Consultar Saldos:**
        * Usa `getBalance` con tu dirección y `address(0)` para ETH, o la dirección del token para ERC-20.
        * Usa `getBankStats` para ver el TVL y capacidad restante.
    * **Retirar:**
        * Llama a `withdrawETH(amountInWei)` o `withdrawERC20(tokenAddress, amountWithDecimals)`.

---

## 🤔 Notas de Diseño y Trade-offs

* **Control de Acceso (`Ownable`):** Se eligió `Ownable` por simplicidad, adecuado para un control administrativo centralizado (agregar tokens). Para sistemas más complejos, `AccessControl` de OpenZeppelin permitiría roles más granulares (ej: un rol para pausar, otro para actualizar oráculos).
* **Separación ETH vs ERC-20:** Las funciones `deposit`/`withdraw` se separaron (`depositETH`, `depositERC20`, etc.) para mayor claridad y seguridad, evitando la complejidad de manejar `msg.value` y `transferFrom` en una sola función. Mejora la UX al ser explícito.
* **TVL vs Total Depositado:** Se renombró la variable principal a `totalValueLockedUSD` (TVL) en lugar de un `totalDepositedUSD` acumulativo. Esto refleja mejor el valor *actual* en el contrato, una métrica estándar en DeFi, aunque requiera restar en los retiros.
* **Conversión de Decimales (`Math.mulDiv`):** Se optó por usar `mulDiv` de OpenZeppelin en `getAmountInUSD` para realizar la conversión de decimales de forma segura contra desbordamientos (overflows), aunque consuma un poco más de gas que una multiplicación/división simple. La seguridad prima sobre la micro-optimización de gas en este caso.
* **Oráculos Chainlink:** La dependencia de oráculos externos introduce un punto de confianza (en la red de Chainlink) y posibles costos (si se usaran feeds que requieren pago en mainnet). Es el estándar de la industria para obtener datos del mundo real de forma segura. Se asume que los oráculos proveen precios precisos y actualizados.
* **No Actualizable (No-Upgradable):** Este contrato no implementa patrones de proxy (como UUPS o Transparent). Cualquier cambio requeriría desplegar una nueva versión y migrar los fondos/estados, lo cual es una decisión común para contratos más simples o en etapas tempranas.

---

## 📜 Autoría

* **Autor:** @Tarrigo
* **Proyecto:** KipuBank V2 — Bóveda multi-activo con límite en USD.
* **Licencia:** MIT
