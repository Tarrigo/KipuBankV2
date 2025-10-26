// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

// Imports de OpenZeppelin y Chainlink
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import "@chainlink/contracts/src/v0.8/interfaces/AggregatorV3Interface.sol";
import "@openzeppelin/contracts/utils/math/Math.sol";

/**
 * @title KipuBankV2
 * @author (Tu Nombre)
 * @notice A multi-token vault (ETH & ERC-20) with a USD-based deposit cap
 * and access control.
 * @dev Inherits from Ownable for administrative control.
 */
contract KipuBankV2 is Ownable {
    // --- LIBRARIES ---
    using SafeERC20 for IERC20;

    /*//////////////////////////////////////////////////////////////
    //               TYPE DECLARATIONS & CONSTANTS
    //////////////////////////////////////////////////////////////*/

    /// @notice We use 6 decimals for all internal USD accounting (USDC standard)
    uint8 public constant USD_DECIMALS = 6;

    /// @notice Sentinel address to represent native ETH
    address public constant ETH_ADDRESS = address(0);

    /// @notice Global deposit limit for the bank, expressed in USD (with 6 decimals)
    uint256 public immutable BANK_CAP_USD;

    /*//////////////////////////////////////////////////////////////
    //                       STATE VARIABLES
    //////////////////////////////////////////////////////////////*/

    /// @notice Total value of all assets currently locked in the bank, in USD (with 6 decimals)
    uint256 public totalValueLockedUSD;

    /// @notice Nested mapping for multi-token accounting
    /// @dev (User => Token => Amount)
    mapping(address => mapping(address => uint256)) public balances;

    /// @notice Mapping of Chainlink oracles
    /// @dev (Token => Price Feed Oracle Interface)
    mapping(address => AggregatorV3Interface) public tokenOracles;

    /*//////////////////////////////////////////////////////////////
    //                         ERRORS
    //////////////////////////////////////////////////////////////*/

    /// @notice Thrown when an amount of 0 is passed to a function that requires value.
    error KipuBank_ZeroAmount();
    
    /// @notice Thrown when the native ETH transfer fails.
    error KipuBank_SendFailed();

    /// @notice Thrown when a user tries to withdraw more than their available balance.
    error KipuBank_InsufficientBalance(uint256 attempted, uint256 balance);

    /// @notice Thrown when interacting with an ERC-20 token that is not supported (no oracle).
    error KipuBank_TokenNotSupported(address token);

    /// @notice Thrown when sending ETH directly to the contract (fallback/receive).
    error KipuBank_DirectETHTransferNotAllowed();

    /// @notice Thrown when calling an ERC-20 function with the ETH sentinel address (address(0)).
    error KipuBank_MustUseETHAddress();

    /// @notice Thrown when a deposit would exceed the total bank cap (TVL).
    error KipuBank_AmountExceedsCap(uint256 depositValueUSD, uint256 remainingCapUSD);
    
    /// @notice Thrown when the Chainlink price feed is invalid or returns a stale/zero price.
    error KipuBank_InvalidPriceFeed(address token);

    /// @notice Thrown if the constructor receives invalid parameters.
    error KipuBank_InvalidConstructorParams(uint256 bankCapUSD, address ethUsdOracle);

    /*//////////////////////////////////////////////////////////////
    //                         EVENTS
    //////////////////////////////////////////////////////////////*/

    event Deposit(
        address indexed user,
        address indexed token,
        uint256 amount,
        uint256 valueUSD
    );
    event Withdrawal(
        address indexed user,
        address indexed token,
        uint256 amount,
        uint256 valueUSD
    );
    event TokenSupported(address indexed token, address indexed oracle);

    /*//////////////////////////////////////////////////////////////
    //                       CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/
    
    /**
     * @param _bankCapUSD The total bank limit in USD (e.g., 1,000,000 * 10**6)
     * @param _ethUsdOracle The address of the ETH/USD Chainlink price feed
     */
    constructor(uint256 _bankCapUSD, address _ethUsdOracle) Ownable(msg.sender) {
        if (_bankCapUSD == 0 || _ethUsdOracle == address(0)) {
            revert KipuBank_InvalidConstructorParams(_bankCapUSD, _ethUsdOracle);
        }
        BANK_CAP_USD = _bankCapUSD;

        tokenOracles[ETH_ADDRESS] = AggregatorV3Interface(_ethUsdOracle);
        emit TokenSupported(ETH_ADDRESS, _ethUsdOracle);
    }

    /*//////////////////////////////////////////////////////////////
    //               RECEIVE / FALLBACK
    //////////////////////////////////////////////////////////////*/
    
    /// @notice Rejects direct ETH transfers. Users must call depositETH().
    receive() external payable {
        revert KipuBank_DirectETHTransferNotAllowed();
    }

    /// @notice Rejects calls to non-existent functions.
    fallback() external payable {
        revert KipuBank_DirectETHTransferNotAllowed();
    }

    /*//////////////////////////////////////////////////////////////
    //                       MODIFIERS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Ensures that the token is supported (has a price feed)
     * @param _token The address of the token to check
     */
    modifier supportedToken(address _token) {
        if (address(tokenOracles[_token]) == address(0)) {
            revert KipuBank_TokenNotSupported(_token);
        }
        _;
    }

    /*//////////////////////////////////////////////////////////////
    //                   ADMIN FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Adds a new supported ERC-20 token and its price feed.
     * @param _token The address of the ERC-20 contract.
     * @param _oracle The address of the Token/USD Chainlink price feed.
     */
    function addSupportedToken(address _token, address _oracle) external onlyOwner {
        if (_token == address(0) || _oracle == address(0)) {
            revert KipuBank_ZeroAmount();
        }
        tokenOracles[_token] = AggregatorV3Interface(_oracle);
        emit TokenSupported(_token, _oracle);
    }

    /*//////////////////////////////////////////////////////////////
    //                 CORE FUNCTIONS (DEPOSITS)
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Deposits native ETH into the bank.
     * @dev Uses msg.value as the amount.
     */
    function depositETH() external payable {
        uint256 amount = msg.value;
        if (amount == 0) revert KipuBank_ZeroAmount();

        uint256 depositValueUSD = getAmountInUSD(ETH_ADDRESS, amount);

        uint256 remainingCapUSD;
        unchecked {
            remainingCapUSD = BANK_CAP_USD - totalValueLockedUSD;
        }
        if (depositValueUSD > remainingCapUSD) {
            revert KipuBank_AmountExceedsCap({
                depositValueUSD: depositValueUSD,
                remainingCapUSD: remainingCapUSD
            });
        }

        totalValueLockedUSD += depositValueUSD;
        balances[msg.sender][ETH_ADDRESS] += amount;

        emit Deposit(msg.sender, ETH_ADDRESS, amount, depositValueUSD);
    }

    /**
     * @notice Deposits ERC-20 tokens into the bank.
     * @param _token The address of the ERC-20 token.
     * @param _amount The amount of tokens to deposit.
     */
    function depositERC20(address _token, uint256 _amount) external supportedToken(_token) {
        if (_amount == 0) revert KipuBank_ZeroAmount();
        if (_token == ETH_ADDRESS) revert KipuBank_MustUseETHAddress();

        uint256 depositValueUSD = getAmountInUSD(_token, _amount);

        uint256 remainingCapUSD;
        unchecked {
            remainingCapUSD = BANK_CAP_USD - totalValueLockedUSD;
        }
        if (depositValueUSD > remainingCapUSD) {
            revert KipuBank_AmountExceedsCap({
                depositValueUSD: depositValueUSD,
                remainingCapUSD: remainingCapUSD
            });
        }

        totalValueLockedUSD += depositValueUSD;
        balances[msg.sender][_token] += _amount;

        IERC20(_token).safeTransferFrom(msg.sender, address(this), _amount);

        emit Deposit(msg.sender, _token, _amount, depositValueUSD);
    }

    /*//////////////////////////////////////////////////////////////
    //                  CORE FUNCTIONS (WITHDRAWALS)
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Withdraws native ETH from the bank.
     * @param _amount The amount of wei to withdraw.
     */
    function withdrawETH(uint256 _amount) external {
        if (_amount == 0) revert KipuBank_ZeroAmount();

        uint256 userBalance = balances[msg.sender][ETH_ADDRESS];
        if (_amount > userBalance) {
            revert KipuBank_InsufficientBalance({attempted: _amount, balance: userBalance});
        }

        uint256 withdrawValueUSD = getAmountInUSD(ETH_ADDRESS, _amount);

        unchecked {
            balances[msg.sender][ETH_ADDRESS] = userBalance - _amount;
            totalValueLockedUSD -= withdrawValueUSD;
        }

        _safeSend(msg.sender, _amount);

        emit Withdrawal(msg.sender, ETH_ADDRESS, _amount, withdrawValueUSD);
    }

    /**
     * @notice Withdraws ERC-20 tokens from the bank.
     * @param _token The address of the ERC-20 token.
     * @param _amount The amount of tokens to withdraw.
     */
    function withdrawERC20(address _token, uint256 _amount) external supportedToken(_token) {
        if (_amount == 0) revert KipuBank_ZeroAmount();
        if (_token == ETH_ADDRESS) revert KipuBank_MustUseETHAddress();

        uint256 userBalance = balances[msg.sender][_token];
        if (_amount > userBalance) {
            revert KipuBank_InsufficientBalance({attempted: _amount, balance: userBalance});
        }

        uint256 withdrawValueUSD = getAmountInUSD(_token, _amount);

        unchecked {
            balances[msg.sender][_token] = userBalance - _amount;
            totalValueLockedUSD -= withdrawValueUSD;
        }

        IERC20(_token).safeTransfer(msg.sender, _amount);

        emit Withdrawal(msg.sender, _token, _amount, withdrawValueUSD);
    }

    /*//////////////////////////////////////////////////////////////
    //                CONVERSION FUNCTION (VIEW)
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Converts a token amount to its USD value (with 6 decimals).
     * @param _token The address of the token.
     * @param _amount The amount of the token (in its native decimals).
     * @return valueInUSD The equivalent value in USD, normalized to 6 decimals.
     */
    function getAmountInUSD(address _token, uint256 _amount)
        public
        view
        supportedToken(_token)
        returns (uint256 valueInUSD)
    {
        AggregatorV3Interface oracle = tokenOracles[_token];

        (, int256 price, , , ) = oracle.latestRoundData();
        if (price <= 0) revert KipuBank_InvalidPriceFeed(_token);

        uint8 oracleDecimals = oracle.decimals();

        uint8 tokenDecimals;
        if (_token == ETH_ADDRESS) {
            tokenDecimals = 18;
        } else {
            tokenDecimals = IERC20Metadata(_token).decimals();
        }

        // Paso 1: Convertir amount de tokenDecimals a oracleDecimals
        uint256 valueInOracleDecimals = Math.mulDiv(
            _amount,
            uint256(price),
            (10**tokenDecimals)
        );

        // Paso 2: Convertir valor de oracleDecimals a USD_DECIMALS
        valueInUSD = Math.mulDiv(
            valueInOracleDecimals,
            (10**USD_DECIMALS),
            (10**oracleDecimals)
        );
    }

    /*//////////////////////////////////////////////////////////////
    //                     VIEW FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Returns the token balance for a specific user.
     */
    function getBalance(address _user, address _token) external view returns (uint256) {
        return balances[_user][_token];
    }

    /**
     * @notice Returns the oracle address for a specific token.
     */
    function getOracle(address _token) external view returns (address) {
        return address(tokenOracles[_token]);
    }

    /**
     * @notice Returns key statistics about the bank's state.
     * @return bankCapUSD The total capacity of the bank.
     * @return totalValueLocked The current Total Value Locked (TVL).
     * @return remainingCapUSD The remaining capacity.
     */
    function getBankStats()
        external
        view
        returns (
            uint256 bankCapUSD,
            uint256 totalValueLocked,
            uint256 remainingCapUSD
        )
    {
        bankCapUSD = BANK_CAP_USD;
        totalValueLocked = totalValueLockedUSD;
        unchecked {
            // Seguro porque el TVL nunca puede exceder el CAP
            remainingCapUSD = bankCapUSD - totalValueLocked;
        }
        return (bankCapUSD, totalValueLocked, remainingCapUSD);
    }

    /*//////////////////////////////////////////////////////////////
    //                 PRIVATE FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /// @notice (Same as V1) Safely sends ETH.
    function _safeSend(address to, uint256 amount) private {
        (bool success, ) = to.call{value: amount}("");
        if (!success) revert KipuBank_SendFailed();
    }
}
