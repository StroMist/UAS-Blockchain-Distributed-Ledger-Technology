// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

contract MangoHandover {
    enum Status {
        NONE,
        DIAJUKAN,
        DITERIMA,
        DITOLAK
    }

    struct Lot {
        bytes32 kodeLot;
        address koperasi;
        address rumahKemas;
        address penanggungJawab;
        Status status;
        uint64 updatedAt;
    }

    mapping(bytes32 => Lot) public lots;

    event HandoverSubmitted(
        bytes32 indexed kodeLot,
        address indexed koperasi,
        address indexed rumahKemas
    );
    event HandoverAccepted(
        bytes32 indexed kodeLot,
        address indexed penanggungJawabBaru
    );
    event HandoverRejected(
        bytes32 indexed kodeLot,
        address indexed rumahKemas
    );

    error EmptyLotCode();
    error ZeroAddress();
    error SameParty();
    error LotAlreadyExists(bytes32 kodeLot);
    error UnauthorizedCaller(address caller, address expected);
    error InvalidLotStatus(bytes32 kodeLot, Status expected, Status actual);

    function ajukanSerahTerima(bytes32 kodeLot, address rumahKemas) external {
        if (kodeLot == bytes32(0)) revert EmptyLotCode();
        if (rumahKemas == address(0)) revert ZeroAddress();
        if (rumahKemas == msg.sender) revert SameParty();
        if (lots[kodeLot].status != Status.NONE) revert LotAlreadyExists(kodeLot);

        lots[kodeLot] = Lot({
            kodeLot: kodeLot,
            koperasi: msg.sender,
            rumahKemas: rumahKemas,
            penanggungJawab: msg.sender,
            status: Status.DIAJUKAN,
            updatedAt: uint64(block.timestamp)
        });

        emit HandoverSubmitted(kodeLot, msg.sender, rumahKemas);
    }

    function terimaSerahTerima(bytes32 kodeLot) external {
        Lot storage lot = lots[kodeLot];
        if (lot.status != Status.DIAJUKAN) {
            revert InvalidLotStatus(kodeLot, Status.DIAJUKAN, lot.status);
        }
        if (msg.sender != lot.rumahKemas) {
            revert UnauthorizedCaller(msg.sender, lot.rumahKemas);
        }

        lot.penanggungJawab = msg.sender;
        lot.status = Status.DITERIMA;
        lot.updatedAt = uint64(block.timestamp);

        emit HandoverAccepted(kodeLot, msg.sender);
    }

    function tolakSerahTerima(bytes32 kodeLot) external {
        Lot storage lot = lots[kodeLot];
        if (lot.status != Status.DIAJUKAN) {
            revert InvalidLotStatus(kodeLot, Status.DIAJUKAN, lot.status);
        }
        if (msg.sender != lot.rumahKemas) {
            revert UnauthorizedCaller(msg.sender, lot.rumahKemas);
        }

        lot.status = Status.DITOLAK;
        lot.updatedAt = uint64(block.timestamp);

        emit HandoverRejected(kodeLot, msg.sender);
    }
}
