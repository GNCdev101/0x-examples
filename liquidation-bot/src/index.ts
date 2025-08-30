import { ethers } from "ethers";
import { MarginTrading } from "../../swap-v2-with-foundry/src/MarginTrading"; // This is a placeholder for the ABI

const provider = new ethers.providers.JsonRpcProvider("http://localhost:8545"); // Replace with your provider
const privateKey = "your-private-key"; // Replace with your private key
const wallet = new ethers.Wallet(privateKey, provider);

const marginTradingAddress = "your-contract-address"; // Replace with your contract address
const marginTradingABI = []; // Replace with your contract ABI

const marginTrading = new ethers.Contract(
  marginTradingAddress,
  marginTradingABI,
  wallet
) as MarginTrading;

async function main() {
  console.log("Starting liquidation bot...");

  const nextPositionId = await marginTrading.nextPositionId();

  for (let i = 0; i < nextPositionId; i++) {
    const position = await marginTrading.positions(i);
    if (position.trader === ethers.constants.AddressZero) {
      continue; // Position has been closed or liquidated
    }

    const currentPrice = await marginTrading.getPrice(position.tradingToken);

    let isLiquidatable = false;
    if (position.isLong) {
      if (currentPrice.lte(position.liquidationPrice)) {
        isLiquidatable = true;
      }
    } else {
      if (currentPrice.gte(position.liquidationPrice)) {
        isLiquidatable = true;
      }
    }

    if (isLiquidatable) {
      console.log(`Liquidating position ${i}...`);
      try {
        const tx = await marginTrading.liquidate(i, "0x", 0); // Placeholder for swap data
        await tx.wait();
        console.log(`Position ${i} liquidated successfully!`);
      } catch (error) {
        console.error(`Failed to liquidate position ${i}:`, error);
      }
    }
  }
}

main().catch((error) => {
  console.error("An error occurred in the liquidation bot:", error);
  process.exit(1);
});
