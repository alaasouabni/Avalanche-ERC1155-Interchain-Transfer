// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IERC1155} from "openzeppelin-contracts/contracts/token/ERC1155/IERC1155.sol";
import {ERC1155Holder} from "openzeppelin-contracts/contracts/token/ERC1155/utils/ERC1155Holder.sol";
import {ReentrancyGuard} from "openzeppelin-contracts/contracts/utils/ReentrancyGuard.sol";
import {Ownable2Step} from "openzeppelin-contracts/contracts/access/Ownable2Step.sol";
import {Ownable} from "openzeppelin-contracts/contracts/access/Ownable.sol";

import {ITeleporterMessenger, ITeleporterReceiver, ITeleporterRegistry} from "../teleporter/ITeleporter.sol";

contract ERC1155HomeBridge is ERC1155Holder, ReentrancyGuard, Ownable2Step, ITeleporterReceiver {
    IERC1155 public immutable token;
    ITeleporterRegistry public immutable registry;
    bytes32 public immutable remoteBlockchainID;
    address public remoteBridge;
    mapping(bytes32 => bool) public processed;

    error Unauthorized();
    error BadLengths();

    event RemoteBridgeUpdated(address oldAddr, address newAddr);
    event BridgedOut(address indexed from, address indexed to, uint256[] ids, uint256[] amounts, bytes32 nonce);
    event Unlocked(address indexed to, uint256[] ids, uint256[] amounts, bytes32 nonce);

    struct XferBatch {
        address to;
        uint256[] ids;
        uint256[] amounts;
        bytes data;
    }

    constructor(address _token, address _registry, bytes32 _remoteBlockchainID, address _remoteBridge, address _owner)
        Ownable(_owner)
    {
        token = IERC1155(_token);
        registry = ITeleporterRegistry(_registry);
        remoteBlockchainID = _remoteBlockchainID;
        remoteBridge = _remoteBridge;
    }

    function setRemoteBridge(address newAddr) external onlyOwner {
        emit RemoteBridgeUpdated(remoteBridge, newAddr);
        remoteBridge = newAddr;
    }

    function bridgeOut(
        address to,
        uint256[] calldata ids,
        uint256[] calldata amounts,
        bytes calldata data,
        uint256 dstGasLimit
    ) external nonReentrant {
        if (ids.length != amounts.length) revert BadLengths();

        // Pull into escrow on Home; requires prior setApprovalForAll(this, true)
        token.safeBatchTransferFrom(msg.sender, address(this), ids, amounts, data);

        bytes32 nonce = keccak256(abi.encodePacked(block.chainid, msg.sender, ids, amounts, block.number));
        bytes memory payload = abi.encode(nonce, XferBatch({to: to, ids: ids, amounts: amounts, data: data}));

        ITeleporterMessenger messenger = registry.getLatestTeleporter();
        messenger.sendCrossChainMessage(
            ITeleporterMessenger.TeleporterMessageInput({
                destinationBlockchainID: remoteBlockchainID,
                destinationAddress: remoteBridge,
                feeInfo: ITeleporterMessenger.TeleporterFeeInfo({feeTokenAddress: address(0), amount: 0}),
                requiredGasLimit: dstGasLimit,
                allowedRelayerAddresses: new address[](0),
                message: payload
            })
        );

        emit BridgedOut(msg.sender, to, ids, amounts, nonce);
    }

    // Called by Teleporter on a RETURN trip from the remote side to unlock escrow.
    function receiveTeleporterMessage(bytes32 originChainID, address originSenderAddress, bytes calldata message)
        external
        override
    {
        // Verify only the current Messenger calls us, and only the trusted Remote sends payloads.
        if (
            msg.sender != address(registry.getLatestTeleporter()) || originChainID == bytes32(0)
                || originSenderAddress != remoteBridge
        ) revert Unauthorized();

        (bytes32 nonce, XferBatch memory p) = abi.decode(message, (bytes32, XferBatch));
        if (processed[nonce]) revert Unauthorized();
        processed[nonce] = true;

        IERC1155(address(token)).safeBatchTransferFrom(address(this), p.to, p.ids, p.amounts, p.data);
        emit Unlocked(p.to, p.ids, p.amounts, nonce);
    }
}
