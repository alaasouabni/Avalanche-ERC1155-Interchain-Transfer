// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ERC1155} from "openzeppelin-contracts/contracts/token/ERC1155/ERC1155.sol";
import {ERC1155Burnable} from "openzeppelin-contracts/contracts/token/ERC1155/extensions/ERC1155Burnable.sol";
import {Ownable2Step} from "openzeppelin-contracts/contracts/access/Ownable2Step.sol";
import {ReentrancyGuard} from "openzeppelin-contracts/contracts/utils/ReentrancyGuard.sol";
import {Ownable} from "openzeppelin-contracts/contracts/access/Ownable.sol";

import {ITeleporterMessenger, ITeleporterReceiver, ITeleporterRegistry} from "../teleporter/ITeleporter.sol";

contract ERC1155RemoteMirror is ERC1155, ERC1155Burnable, ReentrancyGuard, Ownable2Step, ITeleporterReceiver {
    ITeleporterRegistry public immutable registry; // Teleporter Registry on this chain
    bytes32 public immutable homeBlockchainID; // source blockchainID (bytes32)
    address public homeBridge; // trusted sender on Home (can update)
    mapping(bytes32 => bool) public processed;

    error Unauthorized();
    error BadLengths();

    event Minted(address indexed to, uint256[] ids, uint256[] amounts, bytes32 nonce);
    event BridgedBack(address indexed from, address indexed to, uint256[] ids, uint256[] amounts, bytes32 nonce);

    struct XferBatch {
        address to;
        uint256[] ids;
        uint256[] amounts;
        bytes data;
    }

    constructor(
        string memory baseURI,
        address _registry,
        bytes32 _homeBlockchainID,
        address _homeBridge,
        address _owner
    ) ERC1155(baseURI) Ownable(_owner) {
        registry = ITeleporterRegistry(_registry);
        homeBlockchainID = _homeBlockchainID;
        homeBridge = _homeBridge;
    }

    function setHomeBridge(address newAddr) external onlyOwner {
        homeBridge = newAddr;
    }

    // Receive from Home: mint mirror supply on this chain
    function receiveTeleporterMessage(bytes32 originChainID, address originSenderAddress, bytes calldata message)
        external
        override
    {
        if (
            msg.sender != address(registry.getLatestTeleporter()) || originChainID != homeBlockchainID
                || originSenderAddress != homeBridge
        ) revert Unauthorized();

        (bytes32 nonce, XferBatch memory p) = abi.decode(message, (bytes32, XferBatch));
        if (processed[nonce]) revert Unauthorized();
        processed[nonce] = true;

        _mintBatch(p.to, p.ids, p.amounts, p.data);
        emit Minted(p.to, p.ids, p.amounts, nonce);
    }

    // Burn mirror supply and request unlock on Home
    function bridgeBack(
        address to,
        uint256[] calldata ids,
        uint256[] calldata amounts,
        bytes calldata data,
        bytes32 destBlockchainID,
        address homeBridgeAddress,
        uint256 dstGasLimit
    ) external nonReentrant {
        if (ids.length != amounts.length) revert BadLengths();

        _burnBatch(msg.sender, ids, amounts);

        bytes32 nonce = keccak256(abi.encodePacked(block.chainid, msg.sender, ids, amounts, block.number));
        bytes memory payload = abi.encode(nonce, XferBatch({to: to, ids: ids, amounts: amounts, data: data}));

        ITeleporterMessenger messenger = registry.getLatestTeleporter();
        messenger.sendCrossChainMessage(
            ITeleporterMessenger.TeleporterMessageInput({
                destinationBlockchainID: destBlockchainID,
                destinationAddress: homeBridgeAddress,
                feeInfo: ITeleporterMessenger.TeleporterFeeInfo({feeTokenAddress: address(0), amount: 0}),
                requiredGasLimit: dstGasLimit,
                allowedRelayerAddresses: new address[](0),
                message: payload
            })
        );

        emit BridgedBack(msg.sender, to, ids, amounts, nonce);
    }
}
