// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ERC1155} from "openzeppelin-contracts/contracts/token/ERC1155/ERC1155.sol";
import {Ownable} from "openzeppelin-contracts/contracts/access/Ownable.sol";

contract My1155 is ERC1155, Ownable {
    constructor(string memory baseURI, address owner_) ERC1155(baseURI) Ownable(owner_) {}

    function mintBatch(address to, uint256[] calldata ids, uint256[] calldata amounts, bytes calldata data)
        external
        onlyOwner
    {
        _mintBatch(to, ids, amounts, data);
    }
}
