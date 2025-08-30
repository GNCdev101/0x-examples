// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import "./SimpleTokenSwap.sol";
import "./interfaces/AggregatorV3Interface.sol";

contract MarginTrading is SimpleTokenSwap {
    struct Position {
        address trader;
        address collateralToken;
        address tradingToken;
        uint256 collateralAmount;
        uint256 principalAmount;
        uint256 entryPrice;
        bool isLong;
        uint256 liquidationPrice;
        int256 cumulativeFunding;
    }

    struct Funding {
        int256 rate;
        uint256 lastUpdated;
    }

    mapping(bytes32 => Funding) public fundingRates;
    mapping(uint256 => Position) public positions;
    uint256 public nextPositionId;
    mapping(address => address) public priceFeeds;

    event PositionOpened(
        uint256 indexed positionId,
        address indexed trader,
        address collateralToken,
        address tradingToken,
        uint256 collateralAmount,
        uint256 principalAmount,
        bool isLong
    );
    event PositionClosed(uint256 indexed positionId, address indexed trader, int256 profitOrLoss);

    constructor(
        IWETH _weth,
        address _allowanceHolder
    ) SimpleTokenSwap(_weth, _allowanceHolder) {}

    function setPriceFeed(address token, address feed) external onlyOwner {
        priceFeeds[token] = feed;
    }

    function setFundingRate(address collateralToken, address tradingToken, int256 rate) external onlyOwner {
        bytes32 pair = keccak256(abi.encodePacked(collateralToken, tradingToken));
        fundingRates[pair].rate = rate;
    }

    function getPrice(address token) public view returns (uint256) {
        AggregatorV3Interface priceFeed = AggregatorV3Interface(priceFeeds[token]);
        (, int256 price, , , ) = priceFeed.latestRoundData();
        return uint256(price);
    }

    function applyFunding(uint256 positionId) public {
        Position storage position = positions[positionId];
        bytes32 pair = keccak256(abi.encodePacked(position.collateralToken, position.tradingToken));
        Funding storage funding = fundingRates[pair];

        if (funding.lastUpdated == 0) {
            funding.lastUpdated = block.timestamp;
        }

        uint256 timeElapsed = block.timestamp - funding.lastUpdated;
        if (timeElapsed > 0) {
            int256 fundingPayment = (int256(position.principalAmount) * funding.rate * int256(timeElapsed)) / 1e18;
            position.cumulativeFunding += fundingPayment;
            funding.lastUpdated = block.timestamp;
        }
    }

    function openPosition(
        address collateralToken,
        address tradingToken,
        uint256 collateralAmount,
        uint256 loanAmount,
        bool isLong,
        bytes calldata swapCallData,
        uint256 minAmountOut
    ) external payable {
        IERC20(collateralToken).transferFrom(
            msg.sender,
            address(this),
            collateralAmount
        );

        uint256 balanceBefore = IERC20(tradingToken).balanceOf(address(this));
        fillQuote(
            IERC20(collateralToken),
            IERC20(tradingToken),
            allowanceHolder,
            payable(allowanceHolder),
            swapCallData
        );
        uint256 balanceAfter = IERC20(tradingToken).balanceOf(address(this));
        uint256 amountOut = balanceAfter - balanceBefore;
        require(amountOut >= minAmountOut, "SLIPPAGE_TOO_HIGH");

        uint256 principalAmount = amountOut;
        require(principalAmount > 0, "SWAP_FAILED");

        uint256 entryPrice = getPrice(tradingToken);
        uint256 collateralValue = (collateralAmount * getPrice(collateralToken)) / 1e18;
        uint256 liquidationPrice;

        if (isLong) {
            liquidationPrice = (entryPrice * (principalAmount - collateralValue)) / principalAmount;
        } else {
            liquidationPrice = (entryPrice * (principalAmount + collateralValue)) / principalAmount;
        }

        positions[nextPositionId] = Position({
            trader: msg.sender,
            collateralToken: collateralToken,
            tradingToken: tradingToken,
            collateralAmount: collateralAmount,
            principalAmount: principalAmount,
            entryPrice: entryPrice,
            isLong: isLong,
            liquidationPrice: liquidationPrice,
            cumulativeFunding: 0
        });

        emit PositionOpened(
            nextPositionId,
            msg.sender,
            collateralToken,
            tradingToken,
            collateralAmount,
            principalAmount,
            isLong
        );
        nextPositionId++;
    }

    function closePosition(
        uint256 positionId,
        bytes calldata swapCallData,
        uint256 minAmountOut
    ) external {
        applyFunding(positionId);
        Position storage position = positions[positionId];
        require(position.trader == msg.sender, "NOT_POSITION_OWNER");

        uint256 balanceBefore = IERC20(position.collateralToken).balanceOf(address(this));

        fillQuote(
            IERC20(position.tradingToken),
            IERC20(position.collateralToken),
            allowanceHolder,
            payable(allowanceHolder),
            swapCallData
        );

        uint256 balanceAfter = IERC20(position.collateralToken).balanceOf(address(this));
        uint256 amountOut = balanceAfter - balanceBefore;
        require(amountOut >= minAmountOut, "SLIPPAGE_TOO_HIGH");

        uint256 finalCollateral = amountOut;
        int256 profitOrLoss = int256(finalCollateral) - int256(position.collateralAmount) + position.cumulativeFunding;

        if (profitOrLoss > 0) {
            IERC20(position.collateralToken).transfer(msg.sender, uint256(profitOrLoss));
        }

        IERC20(position.collateralToken).transfer(msg.sender, position.collateralAmount);

        emit PositionClosed(positionId, msg.sender, profitOrLoss);
        delete positions[positionId];
    }

    function liquidate(
        uint256 positionId,
        bytes calldata swapCallData,
        uint256 minAmountOut
    ) external {
        applyFunding(positionId);
        Position storage position = positions[positionId];
        uint256 currentPrice = getPrice(position.tradingToken);

        if (position.isLong) {
            require(currentPrice <= position.liquidationPrice, "NOT_LIQUIDATABLE");
        } else {
            require(currentPrice >= position.liquidationPrice, "NOT_LIQUIDATABLE");
        }

        uint256 balanceBefore = IERC20(position.collateralToken).balanceOf(address(this));
        fillQuote(
            IERC20(position.tradingToken),
            IERC20(position.collateralToken),
            allowanceHolder,
            payable(allowanceHolder),
            swapCallData
        );
        uint256 balanceAfter = IERC20(position.collateralToken).balanceOf(address(this));
        uint256 amountOut = balanceAfter - balanceBefore;
        require(amountOut >= minAmountOut, "SLIPPAGE_TOO_HIGH");

        uint256 remainingCollateral = IERC20(position.collateralToken).balanceOf(address(this));
        IERC20(position.collateralToken).transfer(msg.sender, remainingCollateral);

        delete positions[positionId];
    }
}
