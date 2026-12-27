// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

/// @notice A calendar for two addresses. A day belongs to both or neither.
contract BothHere {
    error InvalidPair();
    error WrongDay(uint256 expected, uint256 actual);
    error AlreadyHere();

    event CheckedIn(address indexed from, address indexed to, uint256 indexed day);
    event SharedDay(address indexed low, address indexed high, uint256 indexed day);

    // One bit per direction per day. Only the sender can set their bit.
    struct Page {
        uint256 fromLow;
        uint256 fromHigh;
    }

    mapping(address low => mapping(address high => mapping(uint256 index => Page))) private pages;

    /// @notice Readers can start scanning at firstDay / 256, skipping pre-deployment pages.
    uint256 public immutable firstDay = block.timestamp / 1 days;

    function today() public view returns (uint256) {
        return block.timestamp / 1 days;
    }

    /// @return shared True only for the second arrival. A late transaction cannot roll into tomorrow.
    function checkIn(address other, uint256 expectedDay) external returns (bool shared) {
        uint256 day = today();
        if (expectedDay != day) revert WrongDay(expectedDay, day);
        (address low, address high) = ordered(msg.sender, other);
        Page storage page = pages[low][high][day / 256];
        uint256 bit = 1 << (day % 256);
        if (msg.sender == low) {
            if (page.fromLow & bit != 0) revert AlreadyHere();
            page.fromLow |= bit;
            shared = page.fromHigh & bit != 0;
        } else {
            if (page.fromHigh & bit != 0) revert AlreadyHere();
            page.fromHigh |= bit;
            shared = page.fromLow & bit != 0;
        }
        emit CheckedIn(msg.sender, other, day);
        if (shared) emit SharedDay(low, high, day);
    }

    /// @notice Responses are in argument order, not arrival or numerical order.
    function attendance(address a, address b, uint256 day) external view returns (bool aHere, bool bHere) {
        (address low, address high) = ordered(a, b);
        Page storage page = pages[low][high][day / 256];
        uint256 bit = 1 << (day % 256);
        bool left = page.fromLow & bit != 0;
        bool right = page.fromHigh & bit != 0;
        return a == low ? (left, right) : (right, left);
    }

    /// @notice Fourteen UTC days from startDay, oldest first. Each day is .., (., .) or ().
    /// @dev The left mark belongs to a and the right mark to b, regardless of address order.
    function strip(address a, address b, uint256 startDay) external view returns (string memory) {
        (address low, address high) = ordered(a, b);
        bytes memory marks = new bytes(28);
        for (uint256 i; i < 14; ++i) {
            // Carry into the next page without wrapping a large startDay back to day zero.
            uint256 offset = startDay % 256 + i;
            Page storage page = pages[low][high][startDay / 256 + offset / 256];
            uint256 bit = 1 << (offset % 256);
            bool lowHere = page.fromLow & bit != 0;
            bool highHere = page.fromHigh & bit != 0;
            marks[2 * i] = (a == low ? lowHere : highHere) ? bytes1("(") : bytes1(".");
            marks[2 * i + 1] = (a == low ? highHere : lowHere) ? bytes1(")") : bytes1(".");
        }
        return string(marks);
    }

    /// @notice 256 days starting at day index * 256. Bit zero is the earliest day.
    function calendar(address a, address b, uint256 index) external view returns (uint256) {
        (address low, address high) = ordered(a, b);
        Page storage page = pages[low][high][index];
        return page.fromLow & page.fromHigh;
    }

    function ordered(address a, address b) private pure returns (address, address) {
        if (a == b || a == address(0) || b == address(0)) revert InvalidPair();
        return a < b ? (a, b) : (b, a);
    }
}
