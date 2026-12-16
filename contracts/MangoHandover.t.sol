// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {MangoHandover} from "./MangoHandover.sol";

interface VmMango {
    struct Log {
        bytes32[] topics;
        bytes data;
        address emitter;
    }
    function prank(address sender) external;
    function warp(uint256 timestamp) external;
    function recordLogs() external;
    function getRecordedLogs() external returns (Log[] memory logs);
}

contract MangoHandoverTest {
    VmMango constant vm = VmMango(
        address(uint160(uint256(keccak256("hevm cheat code"))))
    );

    MangoHandover registry;

    address constant KOPERASI = address(0x1111);
    address constant RUMAH_KEMAS = address(0x2222);
    address constant STRANGER = address(0x9999);

    bytes32 constant LOT_01 = keccak256("LOT-MANGGA-01");

    function setUp() public {
        vm.warp(1000);
        registry = new MangoHandover();
    }

    function _snapshot(bytes32 kodeLot) internal view returns (bytes32) {
        (
            bytes32 id,
            address kop,
            address rk,
            address pj,
            MangoHandover.Status st,
            uint64 ts
        ) = registry.lots(kodeLot);
        return keccak256(abi.encode(id, kop, rk, pj, st, ts));
    }

    // 1. Uji Sukses: Pengajuan lalu penerimaan memindahkan tanggung jawab & memancarkan event
    function testHappyPathAcceptTransfersResponsibility() public {
        vm.recordLogs();
        vm.prank(KOPERASI);
        registry.ajukanSerahTerima(LOT_01, RUMAH_KEMAS);

        (
            ,
            address koperasi,
            address rumahKemas,
            address pjSaatDiajukan,
            MangoHandover.Status statusAwal,
            uint64 updatedAtAwal
        ) = registry.lots(LOT_01);

        require(koperasi == KOPERASI, "koperasi salah");
        require(rumahKemas == RUMAH_KEMAS, "rumah kemas salah");
        require(pjSaatDiajukan == KOPERASI, "pj harus masih koperasi saat diajukan");
        require(statusAwal == MangoHandover.Status.DIAJUKAN, "status harus DIAJUKAN");
        require(updatedAtAwal == 1000, "timestamp salah");

        vm.warp(2000);
        vm.prank(RUMAH_KEMAS);
        registry.terimaSerahTerima(LOT_01);

        (
            ,
            ,
            ,
            address pjSetelahDiterima,
            MangoHandover.Status statusAkhir,
            uint64 updatedAtAkhir
        ) = registry.lots(LOT_01);

        require(pjSetelahDiterima == RUMAH_KEMAS, "pj harus berpindah ke rumah kemas");
        require(statusAkhir == MangoHandover.Status.DITERIMA, "status harus DITERIMA");
        require(updatedAtAkhir == 2000, "timestamp akhir salah");

        VmMango.Log[] memory logs = vm.getRecordedLogs();
        require(logs.length == 2, "harus ada 2 event");
        require(
            logs[1].topics[0] == keccak256("HandoverAccepted(bytes32,address)"),
            "signature event penerimaan salah"
        );
    }

    // 2. Uji Sukses (Alur Tolak): Penolakan mempertahankan tanggung jawab di koperasi
    function testHappyPathRejectKeepsResponsibilityWithKoperasi() public {
        vm.prank(KOPERASI);
        registry.ajukanSerahTerima(LOT_01, RUMAH_KEMAS);

        vm.prank(RUMAH_KEMAS);
        registry.tolakSerahTerima(LOT_01);

        (, , , address pj, MangoHandover.Status status, ) = registry.lots(LOT_01);
        require(status == MangoHandover.Status.DITOLAK, "status harus DITOLAK");
        require(pj == KOPERASI, "pj harus tetap koperasi");
    }

    // 3. Uji Penolakan Aktor: Koperasi tidak bisa menerima atas nama rumah kemas
    function testUnauthorizedKoperasiCannotAccept() public {
        vm.prank(KOPERASI);
        registry.ajukanSerahTerima(LOT_01, RUMAH_KEMAS);

        bytes32 beforeState = _snapshot(LOT_01);

        vm.prank(KOPERASI);
        (bool ok, bytes memory data) = address(registry).call(
            abi.encodeCall(registry.terimaSerahTerima, (LOT_01))
        );

        require(!ok, "koperasi tidak boleh menerima");
        require(
            keccak256(data) ==
                keccak256(
                    abi.encodeWithSelector(
                        MangoHandover.UnauthorizedCaller.selector,
                        KOPERASI,
                        RUMAH_KEMAS
                    )
                ),
            "alasan error aktor salah"
        );
        require(_snapshot(LOT_01) == beforeState, "state tidak boleh berubah");
    }

    // 4. Uji Penolakan Aturan: Penerimaan ulang pada lot yang sudah DITERIMA ditolak
    function testInvalidRuleReacceptRejected() public {
        vm.prank(KOPERASI);
        registry.ajukanSerahTerima(LOT_01, RUMAH_KEMAS);

        vm.prank(RUMAH_KEMAS);
        registry.terimaSerahTerima(LOT_01);

        bytes32 beforeState = _snapshot(LOT_01);

        vm.prank(RUMAH_KEMAS);
        (bool ok, bytes memory data) = address(registry).call(
            abi.encodeCall(registry.terimaSerahTerima, (LOT_01))
        );

        require(!ok, "penerimaan ulang harus ditolak");
        require(
            keccak256(data) ==
                keccak256(
                    abi.encodeWithSelector(
                        MangoHandover.InvalidLotStatus.selector,
                        LOT_01,
                        MangoHandover.Status.DIAJUKAN,
                        MangoHandover.Status.DITERIMA
                    )
                ),
            "alasan error status salah"
        );
        require(_snapshot(LOT_01) == beforeState, "state tidak boleh berubah");
    }

    // 5. Uji Penolakan Aturan: Pendaftaran kode lot duplikat ditolak
    function testInvalidRuleDuplicateLotRejected() public {
        vm.prank(KOPERASI);
        registry.ajukanSerahTerima(LOT_01, RUMAH_KEMAS);

        vm.prank(KOPERASI);
        (bool ok, bytes memory data) = address(registry).call(
            abi.encodeCall(registry.ajukanSerahTerima, (LOT_01, STRANGER))
        );

        require(!ok, "lot duplikat harus ditolak");
        require(
            keccak256(data) ==
                keccak256(
                    abi.encodeWithSelector(
                        MangoHandover.LotAlreadyExists.selector,
                        LOT_01
                    )
                ),
            "error duplikat salah"
        );
    }

    // 6. Perbaikan Pengujian Hasil Evaluasi Risiko:
    // Menutup celah belum terujinya otorisasi tolakSerahTerima dan self-assignment koperasi
    function testRiskFixUnauthorizedRejectAndSameParty() public {
        // Pastikan koperasi tidak bisa menunjuk dirinya sendiri sebagai rumah kemas
        vm.prank(KOPERASI);
        (bool okSelf, bytes memory dataSelf) = address(registry).call(
            abi.encodeCall(registry.ajukanSerahTerima, (LOT_01, KOPERASI))
        );
        require(!okSelf, "self-assignment harus ditolak");
        require(
            keccak256(dataSelf) ==
                keccak256(abi.encodeWithSelector(MangoHandover.SameParty.selector)),
            "error SameParty salah"
        );

        // Buat pengajuan sah, lalu uji pihak luar mencoba menolak serah terima
        vm.prank(KOPERASI);
        registry.ajukanSerahTerima(LOT_01, RUMAH_KEMAS);
        bytes32 beforeState = _snapshot(LOT_01);

        vm.prank(STRANGER);
        (bool okReject, bytes memory dataReject) = address(registry).call(
            abi.encodeCall(registry.tolakSerahTerima, (LOT_01))
        );
        require(!okReject, "stranger tidak boleh menolak");
        require(
            keccak256(dataReject) ==
                keccak256(
                    abi.encodeWithSelector(
                        MangoHandover.UnauthorizedCaller.selector,
                        STRANGER,
                        RUMAH_KEMAS
                    )
                ),
            "error otorisasi tolak salah"
        );
        require(_snapshot(LOT_01) == beforeState, "state tidak boleh berubah");
    }
}
