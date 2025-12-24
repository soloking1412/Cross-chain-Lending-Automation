// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * @title IReactiveService
 * @notice Interface for Reactive Network system contract
 */
interface IReactiveService {
    /**
     * @notice Subscribe to events from a specific contract
     * @param chain_id The chain ID to monitor
     * @param _contract The contract address to monitor
     * @param topic_0 Event signature (keccak256 hash)
     * @param topic_1 First indexed parameter (or REACTIVE_IGNORE)
     * @param topic_2 Second indexed parameter (or REACTIVE_IGNORE)
     * @param topic_3 Third indexed parameter (or REACTIVE_IGNORE)
     */
    function subscribe(
        uint256 chain_id,
        address _contract,
        uint256 topic_0,
        uint256 topic_1,
        uint256 topic_2,
        uint256 topic_3
    ) external;

    /**
     * @notice Unsubscribe from events
     * @param chain_id The chain ID to stop monitoring
     * @param _contract The contract address to stop monitoring
     * @param topic_0 Event signature
     * @param topic_1 First indexed parameter
     * @param topic_2 Second indexed parameter
     * @param topic_3 Third indexed parameter
     */
    function unsubscribe(
        uint256 chain_id,
        address _contract,
        uint256 topic_0,
        uint256 topic_1,
        uint256 topic_2,
        uint256 topic_3
    ) external;
}
