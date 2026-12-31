package com.langlicai.portfolio;

import java.math.BigDecimal;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.ArrayList;
import java.util.List;
import java.util.Random;
import java.util.UUID;

/** Produces deterministic ledgers and their Android replay results for Swift tests. */
public final class LedgerOracle {
    private static String id(int sample, int sequence) {
        return UUID.nameUUIDFromBytes((sample + ":" + sequence).getBytes(StandardCharsets.UTF_8)).toString();
    }
    public static void main(String[] args) throws Exception {
        Path directory = Paths.get(args[0]);
        String[] symbols = {"AAPL", "MSFT", "HK00700", "HK09988", "600519", "000001"};
        String[] currencies = {"USD", "USD", "HKD", "HKD", "CNY", "CNY"};
        for (int sample = 0; sample < 64; sample++) {
            Random random = new Random(1937L + sample);
            List<Ledger.Entry> entries = new ArrayList<>();
            int[] held = new int[symbols.length];
            for (int i = 0; i < 100; i++) {
                int index = random.nextInt(symbols.length);
                String kind;
                String symbol = "";
                BigDecimal shares = BigDecimal.ZERO, price = BigDecimal.ZERO;
                BigDecimal amount;
                int event = random.nextInt(10);
                if (event < 2) {
                    kind = event == 0 ? "deposit" : "withdrawal";
                    amount = BigDecimal.valueOf(100 + random.nextInt(100000), 2);
                } else {
                    boolean sell = held[index] > 0 && random.nextBoolean();
                    int quantity = sell ? 1 + random.nextInt(held[index]) : 1 + random.nextInt(20);
                    kind = sell ? "sell" : "buy";
                    symbol = symbols[index];
                    shares = BigDecimal.valueOf(quantity);
                    price = BigDecimal.valueOf(1 + random.nextInt(100000), 3);
                    amount = shares.multiply(price);
                    held[index] += sell ? -quantity : quantity;
                }
                Ledger.Entry entry = new Ledger.Entry(id(sample,i), kind, currencies[index], symbol,
                        symbol, "", 1798642800000L + i * 60000L, amount, shares, price);
                // Voided cash entries do not affect the generated holdings.
                entry.voided = symbol.isEmpty() && random.nextInt(4) == 0;
                entries.add(entry);
            }
            String stem = String.format(java.util.Locale.ROOT, "%02d", sample);
            Files.write(directory.resolve(stem + ".csv"), LedgerCsv.encode(entries));
            Ledger.State state = Ledger.replay(entries);
            StringBuilder result = new StringBuilder();
            state.cash.forEach((currency, value) -> result.append("C|").append(currency).append('|').append(value.toPlainString()).append('\n'));
            state.positions.forEach((key, p) -> result.append("P|").append(key).append('|')
                    .append(p.shares.toPlainString()).append('|').append(p.cost.toPlainString()).append('\n'));
            for (Ledger.RealizedSale sale : state.sales) {
                result.append("S|").append(sale.id).append('|').append(sale.releasedCost.toPlainString())
                        .append('|').append(sale.pnl.toPlainString()).append('\n');
            }
            Files.writeString(directory.resolve(stem + ".expected"), result);
        }
    }
}
