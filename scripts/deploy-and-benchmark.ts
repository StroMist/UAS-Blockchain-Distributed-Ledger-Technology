import fs from "node:fs";
import { network } from "hardhat";
import { keccak256, toHex } from "viem";

interface DummyLot {
  kodeLot: string;
  varietas: string;
  beratKg: number;
  catatanOffChain: string;
}

function hitungStatistik(values: number[]) {
  const sorted = [...values].sort((a, b) => a - b);
  const mid = Math.floor(sorted.length / 2);
  const median =
    sorted.length % 2 !== 0
      ? sorted[mid]
      : Number(((sorted[mid - 1] + sorted[mid]) / 2).toFixed(2));
  const min = sorted[0];
  const max = sorted[sorted.length - 1];
  const range = Number((max - min).toFixed(2));
  return { median, min, max, range };
}

async function main() {
  const dummyLots: DummyLot[] = JSON.parse(
    fs.readFileSync(new URL("../data/dummy-lots.json", import.meta.url), "utf-8")
  );

  const { viem } = await network.connect();
  const [koperasiClient, rumahKemasClient] = await viem.getWalletClients();
  const publicClient = await viem.getPublicClient();

  // 1. Deploy Smart Contract
  const mangoHandover = await viem.deployContract("MangoHandover");
  console.log("=== DEPLOYMENT BERHASIL ===");
  console.log("Contract Address :", mangoHandover.address);
  console.log("Akun Koperasi    :", koperasiClient.account.address);
  console.log("Akun Rumah Kemas :", rumahKemasClient.account.address);
  console.log("===========================\n");

  // 2. Pengukuran Gas & Waktu Submit-ke-Receipt (5 Ulangan dari dummy-lots.json)
  const submitResults: { run: number; lot: string; gas: number; latencyMs: number; effectiveGasPriceWei: string }[] = [];
  const acceptResults: { run: number; lot: string; gas: number; latencyMs: number; effectiveGasPriceWei: string }[] = [];

  for (let i = 0; i < dummyLots.length; i++) {
    const item = dummyLots[i];
    const kodeLotHash = keccak256(toHex(item.kodeLot));

    // Operasi 1: ajukanSerahTerima (Koperasi)
    const t0Submit = performance.now();
    const hashSubmit = await mangoHandover.write.ajukanSerahTerima(
      [kodeLotHash, rumahKemasClient.account.address],
      { account: koperasiClient.account }
    );
    const receiptSubmit = await publicClient.waitForTransactionReceipt({
      hash: hashSubmit,
    });
    const t1Submit = performance.now();

    submitResults.push({
      run: i + 1,
      lot: item.kodeLot,
      gas: Number(receiptSubmit.gasUsed),
      latencyMs: Number((t1Submit - t0Submit).toFixed(2)),
      effectiveGasPriceWei: receiptSubmit.effectiveGasPrice.toString(),
    });

    // Operasi 2: terimaSerahTerima (Rumah Kemas)
    const t0Accept = performance.now();
    const hashAccept = await mangoHandover.write.terimaSerahTerima(
      [kodeLotHash],
      { account: rumahKemasClient.account }
    );
    const receiptAccept = await publicClient.waitForTransactionReceipt({
      hash: hashAccept,
    });
    const t1Accept = performance.now();

    acceptResults.push({
      run: i + 1,
      lot: item.kodeLot,
      gas: Number(receiptAccept.gasUsed),
      latencyMs: Number((t1Accept - t0Accept).toFixed(2)),
      effectiveGasPriceWei: receiptAccept.effectiveGasPrice.toString(),
    });
  }

  console.log("DATA MENTAH - ajukanSerahTerima:");
  console.table(submitResults);
  console.log("Statistik Gas ajukanSerahTerima     :", hitungStatistik(submitResults.map((r) => r.gas)));
  console.log("Statistik Latensi ajukanSerahTerima :", hitungStatistik(submitResults.map((r) => r.latencyMs)));

  console.log("\nDATA MENTAH - terimaSerahTerima:");
  console.table(acceptResults);
  console.log("Statistik Gas terimaSerahTerima     :", hitungStatistik(acceptResults.map((r) => r.gas)));
  console.log("Statistik Latensi terimaSerahTerima :", hitungStatistik(acceptResults.map((r) => r.latencyMs)));
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});