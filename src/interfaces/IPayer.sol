// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * @title IPayer
 * @notice Interface for contracts that pay for Reactive Network services
 */
interface IPayer {
    /**
     * @notice Returns the amount of native tokens to pay for services
     */
    function pay() external payable returns (uint256);
}
