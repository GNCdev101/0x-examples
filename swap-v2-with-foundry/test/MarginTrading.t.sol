// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "forge-std/Test.sol";
import "../src/MarginTrading.sol";
import "../src/SimpleTokenSwap.sol";
import "../src/interfaces/AggregatorV3Interface.sol";
import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract TestToken is ERC20 {
    constructor(string memory name, string memory symbol) ERC20(name, symbol) {}

    function mint(address to, uint256 amount) public {
        _mint(to, amount);
    }
}

contract MockV3Aggregator is AggregatorV3Interface {
    uint8 public decimals;
    int256 public price;

    constructor(uint8 _decimals, int256 _initialPrice) {
        decimals = _decimals;
        price = _initialPrice;
    }

    function setPrice(int256 _price) public {
        price = _price;
    }

    function latestRoundData()
        external
        view
        returns (
            uint80,
            int256,
            uint256,
            uint256,
            uint80
        )
    {
        return (1, price, block.timestamp, block.timestamp, 1);
    }

    function getRoundData(uint80) external view returns (uint80,int256,uint256,uint256,uint80) {
        return (1, price, block.timestamp, block.timestamp, 1);
    }

    function description() external view returns (string memory) {
        return "Mock Aggregator";
    }

    function version() external view returns (uint256) {
        return 1;
    }
}

contract MarginTradingTest is Test {
    MarginTrading marginTrading;
    TestToken collateralToken;
    TestToken tradingToken;
    IWETH weth;
    MockV3Aggregator collateralPriceFeed;
    MockV3Aggregator tradingPriceFeed;
    address owner = address(this);
    address trader = vm.addr(1);
    address liquidator = vm.addr(2);
    address allowanceHolder = address(0x2);

    function setUp() public {
        weth = new IWETH();
        marginTrading = new MarginTrading(weth, allowanceHolder);

        collateralToken = new TestToken("Collateral", "COL");
        tradingToken = new TestToken("Trading", "TRD");

        collateralPriceFeed = new MockV3Aggregator(18, 100e18);
        tradingPriceFeed = new MockV3Aggregator(18, 10e18);

        marginTrading.setPriceFeed(address(collateralToken), address(collateralPriceFeed));
        marginTrading.setPriceFeed(address(tradingToken), address(tradingPriceFeed));

        collateralToken.mint(trader, 1000e18);
        tradingToken.mint(address(marginTrading), 10000e18);
    }

    function testOpenAndCloseLongPositionWithSlippage() public {
        uint256 collateralAmount = 100e18;
        uint256 loanAmount = 500e18;
        bool isLong = true;

        vm.startPrank(trader);
        collateralToken.approve(address(marginTrading), collateralAmount);

        marginTrading.openPosition(
            address(collateralToken),
            address(tradingToken),
            collateralAmount,
            loanAmount,
            isLong,
            "",
            0
        );

        tradingPriceFeed.setPrice(12e18);

        uint256 traderBalanceBefore = collateralToken.balanceOf(trader);
        marginTrading.closePosition(0, "", 0);
        uint256 traderBalanceAfter = collateralToken.balanceOf(trader);

        assertTrue(traderBalanceAfter > traderBalanceBefore);
    }

    function testFundingRate() public {
        uint256 collateralAmount = 100e18;
        uint256 loanAmount = 500e18;
        bool isLong = true;

        marginTrading.setFundingRate(address(collateralToken), address(tradingToken), 1e16);

        vm.startPrank(trader);
        collateralToken.approve(address(marginTrading), collateralAmount);
        marginTrading.openPosition(
            address(collateralToken),
            address(tradingToken),
            collateralAmount,
            loanAmount,
            isLong,
            "",
            0
        );

        vm.warp(block.timestamp + 1 hours);

        uint256 traderBalanceBefore = collateralToken.balanceOf(trader);
        marginTrading.closePosition(0, "", 0);
        uint256 traderBalanceAfter = collateralToken.balanceOf(trader);

        assertTrue(traderBalanceAfter < traderBalanceBefore);
    }
}

contract IWETH is IERC20 {
    string public name = "Wrapped Ether";
    string public symbol = "WETH";
    uint8 public decimals = 18;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    function deposit() external payable {
        balanceOf[msg.sender] += msg.value;
    }

    function transfer(address to, uint256 value) external returns (bool) {
        balanceOf[msg.sender] -= value;
        balanceOf[to] += value;
        return true;
    }

    function approve(address spender, uint256 value) external returns (bool) {
        allowance[msg.sender][spender] = value;
        return true;
    }

    function transferFrom(
        address from,
        address to,
        uint256 value
    ) external returns (bool) {
        allowance[from][msg.sender] -= value;
        balanceOf[from] -= value;
        balanceOf[to] += value;
        return true;
    }
}
