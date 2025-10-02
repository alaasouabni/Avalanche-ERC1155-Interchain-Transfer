// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

// Minimal interfaces per Avalanche Teleporter docs
// https://build.avax.network/academy/interchain-messaging/04-icm-basics/03-sending-a-message
interface ITeleporterMessenger {
    struct TeleporterFeeInfo {
        address feeTokenAddress; // set to address(0) to pay 0 fees
        uint256 amount;
    }

    struct TeleporterMessageInput {
        bytes32 destinationBlockchainID; // 32-byte Avalanche blockchainID (not EVM chainId)
        address destinationAddress; // receiver contract on the destination chain
        TeleporterFeeInfo feeInfo; // optional relayer incentive
        uint256 requiredGasLimit; // gas on destination execution
        address[] allowedRelayerAddresses; // optional allowlist
        bytes message; // ABI-encoded payload
    }

    function sendCrossChainMessage(TeleporterMessageInput calldata) external returns (uint256);
}

// https://build.avax.network/academy/interchain-messaging/04-icm-basics/05-receiving-a-message
interface ITeleporterReceiver {
    function receiveTeleporterMessage(bytes32 originChainID, address originSenderAddress, bytes calldata message)
        external;
}

// https://build.avax.network/academy/interchain-messaging/07-icm-registry/04-retrieving-icm-from-registry
interface ITeleporterRegistry {
    function getLatestTeleporter() external view returns (ITeleporterMessenger);
}
