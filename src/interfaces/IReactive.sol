// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import './IPayer.sol';

/**
 * @title IReactive
 * @notice Interface for Reactive Network contracts to receive and react to events
 */
interface IReactive is IPayer {
    struct LogRecord {
        uint256 chain_id;
        address _contract;
        uint256 topic_0;
        uint256 topic_1;
        uint256 topic_2;
        uint256 topic_3;
        bytes data;
        uint256 block_number;
        uint256 op_code;
        uint256 block_hash;
        uint256 tx_hash;
        uint256 log_index;
    }

    event Callback(
        uint256 indexed chain_id,
        address indexed _contract,
        uint64 indexed gas_limit,
        bytes payload
    );

    /**
     * @notice Called by Reactive Network when a subscribed event is detected
     * @param log The event log data
     */
    function react(LogRecord calldata log) external;
}
