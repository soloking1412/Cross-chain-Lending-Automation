// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * @title AbstractCallback
 * @notice Base contract for handling callbacks from Reactive Network
 */
abstract contract AbstractCallback {
    address private immutable CALLBACK_SENDER;

    event CallbackReceived(bytes payload);

    /**
     * @param callbackSender The authorized callback proxy address
     */
    constructor(address callbackSender) {
        CALLBACK_SENDER = callbackSender;
    }

    /**
     * @notice Ensure only authorized callback sender can call
     */
    modifier onlyCallback() {
        require(
            msg.sender == CALLBACK_SENDER,
            "Caller is not authorized callback sender"
        );
        _;
    }

    /**
     * @notice Handle callback from Reactive Network
     * @param payload The callback data
     */
    function callback(bytes calldata payload) external onlyCallback {
        emit CallbackReceived(payload);
        _handleCallback(payload);
    }

    /**
     * @notice Internal function to handle callback logic
     * @param payload The callback data
     */
    function _handleCallback(bytes calldata payload) internal virtual;
}
