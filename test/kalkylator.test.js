// Tests for assets/js/kalkylator.js. The schedules in
// test/fixtures/tariffer-test.json are invented test data.
//
// Run: node --test test/

"use strict";
const test = require("node:test");
const assert = require("node:assert/strict");
const K = require("../assets/js/kalkylator.js");
const { tariffer } = require("./fixtures/tariffer-test.json");

const alfa26 = tariffer[0];
const beta26 = tariffer[2];
const NB = " ";

test("picks the schedule in force on a date", () => {
  assert.equal(K.valjTariff(tariffer, "alfa", "2026-06-15").namn, "Alfa 2026");
  assert.equal(K.valjTariff(tariffer, "alfa", "2026-12-31").namn, "Alfa 2026");
  assert.equal(K.valjTariff(tariffer, "alfa", "2027-01-01").namn, "Alfa 2027");
  assert.equal(K.valjTariff(tariffer, "alfa", "2031-05-01").namn, "Alfa 2027"); // open-ended
});

test("returns none when no schedule covers the date", () => {
  assert.equal(K.valjTariff(tariffer, "alfa", "2025-12-31"), null);
  assert.equal(K.valjTariff(tariffer, "beta", "2027-01-01"), null);
  assert.equal(K.valjTariff(tariffer, "gamma", "2026-06-01"), null);
});

test("zero volume: fixed fees and the minimum only", () => {
  const r = K.arskostnad(alfa26, {});
  assert.equal(r.perKiloOre, 0);
  assert.equal(r.minimiOre, 50000);
  assert.equal(r.totalOre, 200000 + 50000 + 50000);
  const b = K.arskostnad(beta26, { privat: { papper: 0 } });
  assert.equal(b.totalOre, 4 * 100000);
});

test("volume below the minimum is topped up to it", () => {
  const r = K.arskostnad(alfa26, { privat: { papper: 10 } }); // 100 kr
  assert.equal(r.perKiloOre, 10000);
  assert.equal(r.minimiOre, 40000);
  assert.equal(r.totalOre, 10000 + 40000 + 250000);
  const b = K.arskostnad(beta26, { privat: { papper: 100 } }); // 800 kr a year, 200 kr a quarter
  assert.equal(b.minimiOre, 4 * 80000);
  assert.equal(b.totalOre, 400000);
});

test("a quarterly floor sums to exactly four floors, whatever the rounding", () => {
  const b = K.arskostnad(beta26, { privat: { papper: 160.6875 } }); // 1 285,50 kr a year
  assert.equal(b.perKiloOre, 128550);
  assert.equal(b.totalOre, 400000);
});

test("volume above the minimum adds nothing", () => {
  const r = K.arskostnad(alfa26, { privat: { papper: 100 } }); // 1 000 kr
  assert.equal(r.minimiOre, 0);
  assert.equal(r.totalOre, 100000 + 250000);
});

test("several materials and both kinds of use", () => {
  const r = K.arskostnad(alfa26, { privat: { papper: 100, plast: 50 }, ej_privat: { papper: 1000 } });
  assert.equal(r.perKilo.length, 3);
  assert.equal(r.perKiloOre, 100000 + 100000 + 100000);
  assert.throws(() => K.arskostnad(alfa26, { privat: { glas: 1 } }), /ingen avgift/);
});

test("an optional fixed fee can be switched off", () => {
  const med = K.arskostnad(alfa26, { privat: { papper: 100 } });
  const utan = K.arskostnad(alfa26, { privat: { papper: 100 } }, { val: { licens: false } });
  assert.equal(med.totalOre - utan.totalOre, 50000);
});

test("per-kilo only: rates raised, no fixed fees or minimum", () => {
  const r = K.arskostnad(alfa26, { privat: { papper: 10 } }, { endastPerKilo: true, paslag: 0.01 });
  assert.equal(r.fasta.length, 0);
  assert.equal(r.minimiOre, 0);
  assert.equal(r.totalOre, 10100);
});

test("per-kilo only: a chosen optional fee is still charged, apart from the rate", () => {
  const v = { privat: { papper: 10 } };
  const med = K.arskostnad(alfa26, v, { val: { licens: true }, endastPerKilo: true, paslag: 0.01 });
  const utan = K.arskostnad(alfa26, v, { val: { licens: false }, endastPerKilo: true, paslag: 0.01 });
  assert.equal(med.totalOre - utan.totalOre, 50000);
  assert.equal(utan.totalOre, 10100);
  assert.equal(med.minimiOre, 0);
});

test("binding end date", () => {
  assert.equal(K.bindning(alfa26, "2026-12-04").bundenTill, "2027-12-31");
  assert.equal(K.bindning(alfa26, "2026-01-01").bundenTill, "2027-12-31");
  assert.equal(K.bindning(beta26, "2026-12-04").bundenTill, "2027-06-30");
  assert.equal(K.bindning(beta26, "2026-08-31").bundenTill, "2027-02-28");
  assert.equal(K.bindning(beta26, "2027-08-15").bundenTill, "2028-02-29");
});

test("lifetime cost across a year boundary uses the selected prices every year", () => {
  const v = { privat: { papper: 365 } }; // 3 650 kr a year at Alfa 2026 prices
  const l = K.livstid(alfa26, v, "2026-12-04");
  assert.equal(l.till, "2027-12-31");
  assert.deepEqual(l.ar.map((a) => a.ar), [2026, 2027]);
  // 2026: 28 days of volume, 280 kr, topped up to 500; full fixed fees.
  assert.equal(l.ar[0].perKiloOre, 28000);
  assert.equal(l.ar[0].minimiOre, 22000);
  assert.equal(l.ar[0].fastaOre, 250000);
  // The row says how much of the year's volume it covers.
  assert.equal(l.ar[0].dagar, 28);
  assert.equal(l.ar[0].kg, 28);
  assert.equal(l.ar[1].kg, 365);
  // 2027: a full year at the 2026 prices, not Alfa 2027's.
  assert.equal(l.ar[1].perKiloOre, 365000);
  assert.equal(l.totalOre, 28000 + 22000 + 250000 + 365000 + 250000);
});

test("lifetime cost with a quarterly minimum counts each quarter touched", () => {
  const l = K.livstid(beta26, { privat: { papper: 0 } }, "2026-12-04"); // to 2027-06-30
  assert.equal(l.till, "2027-06-30");
  assert.equal(l.ar[0].minimiOre, 100000); // Q4 2026
  assert.equal(l.ar[1].minimiOre, 200000); // Q1 and Q2 2027
  // Each year lists the quarters the minimum applied to.
  assert.deepEqual(l.ar[0].kvartal.map((q) => [q.kvartal, q.fran, q.till]), [[4, "2026-12-04", "2026-12-31"]]);
  assert.deepEqual(l.ar[1].kvartal.map((q) => q.kvartal), [1, 2]);
  assert.equal(l.ar[1].kvartal[0].minimiOre, 100000);
  assert.equal(l.totalOre, 300000);
});

test("statutory fee above the volume limit only", () => {
  const s = { grans_kg: 1000, kr_per_ar: 1250 };
  assert.equal(K.statligAvgiftOre(s, { privat: { papper: 1000 } }), 0);
  assert.equal(K.statligAvgiftOre(s, { privat: { papper: 600 }, ej_privat: { papper: 401 } }), 125000);
});

test("Swedish formats, kronor and kilograms", () => {
  assert.equal(K.kr(123450), "1" + NB + "234,50" + NB + "kr");
  assert.equal(K.kr(5), "0,05" + NB + "kr");
  assert.equal(K.kr(100000000), "1" + NB + "000" + NB + "000,00" + NB + "kr");
  assert.equal(K.kg(1250), "1" + NB + "250" + NB + "kg");
});

test("a category the price list has no rate for is named, not priced", () => {
  const t = { org: "x", namn: "X 2024", per_kg: { privat: { papper: 1 }, ej_privat: {} },
    saknas: { ej_privat: ["plast_ateranvandning"] }, fasta_avgifter: [] };
  assert.throws(() => K.arskostnad(t, { ej_privat: { plast_ateranvandning: 5 } }), /X 2024 har inget pris/);
  assert.equal(K.arskostnad(t, { privat: { papper: 10 } }).totalOre, 1000);
});
