package com.langlicai.portfolio;

import java.util.ArrayList;
import java.util.List;
import java.util.Random;

/** Deterministic inputs evaluated by the Android weather scorer. */
public final class WeatherOracle {
    public static void main(String[] args) {
        Random random = new Random(1729);
        for (int i = 0; i < 512; i++) {
            boolean holdings = i % 2 == 0;
            List<WeatherScoring.Sample> samples = new ArrayList<>();
            int count = i % 31;
            for (int j = 0; j < count; j++) {
                double change = (random.nextInt(2001) - 1000) / 100.0;
                double weight = Math.pow(10, random.nextInt(13) - 6) * (1 + random.nextDouble());
                if (j % 11 == 8) weight = 0;
                if (j % 11 == 9) change = Double.NaN;
                if (j % 11 == 10) weight = Double.POSITIVE_INFINITY;
                samples.add(new WeatherScoring.Sample(change, weight));
            }
            WeatherScoring.Result r = WeatherScoring.score(samples, holdings);
            StringBuilder input = new StringBuilder();
            for (WeatherScoring.Sample s : samples) {
                if (input.length() > 0) input.append(';');
                input.append(s.change).append(',').append(s.weight);
            }
            System.out.println(holdings + "|" + input + "|" + r.temperature + "|" + r.count + "|" +
                r.positiveCount + "|" + r.average + "|" + r.worst + "|" + r.dispersion + "|" +
                r.largestWeight + "|" + r.weather);
        }
    }
}
