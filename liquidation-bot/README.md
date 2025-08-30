# Liquidation Bot

This is a basic liquidation bot for the MarginTrading smart contract. It monitors the contract for positions that are eligible for liquidation and triggers the `liquidate` function.

## Installation

1.  Install the dependencies:
    ```
    npm install
    ```

## Configuration

1.  Open `src/index.ts` and replace the following placeholders with your own values:
    *   `your-provider-url`: The URL of your Ethereum node provider.
    *   `your-private-key`: The private key of the account you want to use for liquidations.
    *   `your-contract-address`: The address of the deployed `MarginTrading` smart contract.
    *   `marginTradingABI`: The ABI of the `MarginTrading` smart contract.

## Usage

1.  Start the bot:
    ```
    npm start
    ```

The bot will then start monitoring the `MarginTrading` smart contract for liquidatable positions.
