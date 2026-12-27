// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {BothHere} from "../src/BothHere.sol";

interface Vm {
    function warp(uint256) external;
    function prank(address) external;
    function expectRevert(bytes calldata) external;
    function expectRevert(bytes4) external;
    function deal(address, uint256) external;
    function recordLogs() external;

    struct Log {
        bytes32[] topics;
        bytes data;
        address emitter;
    }

    function getRecordedLogs() external returns (Log[] memory);
}

contract Guest {
    function arrive(BothHere book, address other, uint256 day) external returns (bool) {
        return book.checkIn(other, day);
    }

    fallback() external {
        revert("no callbacks");
    }
}

contract BothHereTest {
    Vm private constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    address private constant A = address(0x1111);
    address private constant B = address(0x2222);
    address private constant C = address(0x3333);
    BothHere private book;

    function setUp() public {
        vm.warp(0);
        book = new BothHere();
    }

    function arrive(address who, address other, uint256 day) private returns (bool) {
        vm.prank(who);
        return book.checkIn(other, day);
    }

    function checkPair(address a, address b, uint256 day, bool first, bool second) private view {
        (bool x, bool y) = book.attendance(a, b, day);
        require(x == first && y == second, "attendance");
        (x, y) = book.attendance(b, a, day);
        require(y == first && x == second, "reverse");
        uint256 bit = 1 << (day % 256);
        uint256 page = book.calendar(a, b, day / 256);
        require(page == book.calendar(b, a, day / 256), "asymmetric page");
        require((page & bit != 0) == (first && second), "calendar");
    }

    function testOnlyTheSecondArrivalMarksTheCalendar() public {
        vm.warp(42 days);
        vm.recordLogs();
        require(!arrive(B, A, 42));
        checkPair(A, B, 42, false, true);
        vm.expectRevert(BothHere.AlreadyHere.selector);
        arrive(B, A, 42);
        require(arrive(A, B, 42));
        vm.expectRevert(BothHere.AlreadyHere.selector);
        arrive(A, B, 42);
        checkPair(A, B, 42, true, true);
        Vm.Log[] memory logs = vm.getRecordedLogs();
        require(logs.length == 3);
        bytes32 checked = keccak256("CheckedIn(address,address,uint256)");
        checkLog(logs[0], checked, B, A);
        checkLog(logs[1], checked, A, B);
        checkLog(logs[2], keccak256("SharedDay(address,address,uint256)"), A, B);
    }

    function checkLog(Vm.Log memory entry, bytes32 topic, address a, address b) private view {
        require(entry.emitter == address(book) && entry.topics.length == 4);
        require(entry.topics[0] == topic && entry.topics[3] == bytes32(uint256(42)));
        require(entry.topics[1] == bytes32(uint256(uint160(a))));
        require(entry.topics[2] == bytes32(uint256(uint160(b))));
    }

    function testStartOfHistoryAndPageEdges() public {
        vm.warp(511 days + 1 hours);
        book = new BothHere();
        require(book.firstDay() == 511);
        require(!arrive(A, B, 511));
        require(arrive(B, A, 511));
        vm.warp(512 days);
        require(!arrive(B, A, 512));
        require(arrive(A, B, 512));
        vm.warp(514 days);
        require(!arrive(A, B, 514));
        require(arrive(B, A, 514));
        require(book.firstDay() == 511 && book.today() == 514);
        require(book.calendar(A, B, 1) == 1 << 255);
        require(book.calendar(A, B, 2) == 5);
        checkPair(A, B, 513, false, false);
    }

    function testMissedByOneSecond() public {
        vm.warp(256 days - 1);
        require(!arrive(A, B, 255));
        vm.warp(256 days);
        require(book.today() == 256);
        vm.expectRevert(abi.encodeWithSelector(BothHere.WrongDay.selector, 255, 256));
        arrive(B, A, 255);
        vm.expectRevert(abi.encodeWithSelector(BothHere.WrongDay.selector, 257, 256));
        arrive(A, B, 257);
        checkPair(A, B, 256, false, false);
        require(!arrive(B, A, 256));
        checkPair(A, B, 255, true, false);
        checkPair(A, B, 256, false, true);
        require(arrive(A, B, 256));
        require(book.calendar(A, B, 0) == 0 && book.calendar(A, B, 1) == 1);
    }

    function testStripAcrossMidnight() public {
        vm.warp(256 days - 1);
        require(!arrive(B, A, 255));
        vm.warp(256 days);
        require(!arrive(A, B, 256));
        require(book.calendar(A, B, 0) == 0 && book.calendar(A, B, 1) == 0);
        require(keccak256(bytes(book.strip(A, B, 255))) == keccak256(".)(........................."));
        require(keccak256(bytes(book.strip(B, A, 255))) == keccak256("(..)........................"));

        vm.warp(258 days);
        require(!arrive(A, B, 258));
        require(arrive(B, A, 258));
        require(keccak256(bytes(book.strip(A, B, 255))) == keccak256(".)(...()...................."));
    }

    function testStripBoundsAndPairs() public {
        require(!arrive(A, B, 0));
        require(!arrive(C, B, 0));
        vm.warp(13 days);
        require(!arrive(B, A, 13));
        vm.warp(14 days);
        require(!arrive(A, B, 14));
        require(keccak256(bytes(book.strip(A, B, 0))) == keccak256("(..........................)"));
        require(keccak256(bytes(book.strip(A, B, type(uint256).max))) == keccak256("............................"));
        vm.expectRevert(BothHere.InvalidPair.selector);
        book.strip(A, A, 0);
        vm.expectRevert(BothHere.InvalidPair.selector);
        book.strip(B, address(0), 0);
    }

    function testFuzzStrip(uint16 startDay, uint32 pattern) public {
        for (uint256 i; i < 14; ++i) {
            uint256 day = uint256(startDay) + i;
            vm.warp(day * 1 days);
            if (pattern & (1 << (2 * i)) != 0) arrive(A, B, day);
            if (pattern & (2 << (2 * i)) != 0) arrive(B, A, day);
        }
        bytes memory marks = bytes(book.strip(A, B, startDay));
        bytes memory reversed = bytes(book.strip(B, A, startDay));
        require(marks.length == 28 && reversed.length == 28);
        for (uint256 i; i < 14; ++i) {
            (bool a, bool b) = book.attendance(A, B, uint256(startDay) + i);
            require(marks[2 * i] == (a ? bytes1("(") : bytes1(".")));
            require(marks[2 * i + 1] == (b ? bytes1(")") : bytes1(".")));
            require(reversed[2 * i] == (b ? bytes1("(") : bytes1(".")));
            require(reversed[2 * i + 1] == (a ? bytes1(")") : bytes1(".")));
        }
    }

    function testDifferentPairsCannotCompleteEachOther() public {
        vm.warp(0);
        require(!arrive(A, B, 0));
        require(!arrive(B, C, 0));
        require(!arrive(C, A, 0));
        require(arrive(C, B, 0));
        checkPair(A, B, 0, true, false);
        checkPair(A, C, 0, false, true);
        checkPair(B, C, 0, true, true);
    }

    function testInvalidPairs() public {
        uint256 day = book.today();
        vm.expectRevert(BothHere.InvalidPair.selector);
        arrive(A, A, day);
        vm.expectRevert(BothHere.InvalidPair.selector);
        arrive(A, address(0), day);
        vm.expectRevert(BothHere.InvalidPair.selector);
        book.calendar(address(0), A, 0);
        vm.expectRevert(BothHere.InvalidPair.selector);
        book.attendance(B, B, day);
    }

    function testNoPaymentOrReceiverHook() public {
        Guest guest = new Guest();
        uint256 day = book.today();
        vm.deal(address(this), 2);
        (bool ok,) = address(book).call{value: 1}("");
        require(!ok);
        (ok,) = address(book).call{value: 1}(abi.encodeCall(BothHere.checkIn, (address(guest), day)));
        require(!ok && address(book).balance == 0);
        checkPair(address(this), address(guest), day, false, false);
        require(!book.checkIn(address(guest), day));
        require(guest.arrive(book, address(this), day));
        checkPair(address(this), address(guest), day, true, true);
    }

    function testFuzzPagesAgainstDailyModel(uint32 startPage, uint32 pattern) public {
        // Sixteen days straddling a page break, two independent choices per day.
        uint256 start = uint256(startPage) * 256 + 248;
        uint256[2] memory model;
        for (uint256 i; i < 16; ++i) {
            uint256 day = start + i;
            vm.warp(day * 1 days);
            uint256 choice = (pattern >> (2 * i)) & 3;
            bool a = choice & 1 != 0;
            bool b = choice & 2 != 0;
            if (a) require(!arrive(A, B, day));
            if (b) require(arrive(B, A, day) == a);
            if (a && b) model[i / 8] |= 1 << (day % 256);
            checkPair(A, B, day, a, b);
            require(book.calendar(A, B, startPage) == model[0]);
            require(book.calendar(A, B, uint256(startPage) + 1) == model[1]);
        }
    }
}
