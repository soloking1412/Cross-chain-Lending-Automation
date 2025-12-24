// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IReactive} from '../interfaces/IReactive.sol';

/**
 * @title AbstractReactive
 * @notice Base contract for reactive smart contracts
 */
abstract contract AbstractReactive is IReactive {
    uint256 internal constant REACTIVE_IGNORE = 0xa65f96fc951c35ead38878e0f0b7a3c744a6f5ccc1476b313353ce31712313ad;

    address internal constant REACTIVE_SYSTEM_ADDRESS = 0x0000000000000000000000000000000000fffFfF;

    uint256 internal constant CALLBACK_GAS_LIMIT = 1000000;

    /**
     * @notice Ensure only Reactive Network can call
     */
    modifier onlyReactiveNetwork() {
        require(
            msg.sender == REACTIVE_SYSTEM_ADDRESS,
            "Caller is not Reactive Network"
        );
        _;
    }

    /**
     * @notice Default payment implementation
     */
    function pay() external payable virtual override returns (uint256) {
        return 0;
    }

    /**
     * @notice Emit a callback event to trigger action on destination chain
     * @param chainId The destination chain ID
     * @param contractAddress The contract to call on destination chain
     * @param gasLimit Gas limit for the callback
     * @param payload The encoded function call
     */
    function _emitCallback(
        uint256 chainId,
        address contractAddress,
        uint64 gasLimit,
        bytes memory payload
    ) internal {
        emit Callback(chainId, contractAddress, gasLimit, payload);
    }
}
