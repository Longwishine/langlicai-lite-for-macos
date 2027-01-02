package com.langlicai.portfolio;

import java.nio.charset.StandardCharsets;
import java.util.Base64;
import java.util.Collections;

/** Emits test cases using the unmodified Android matcher. */
public final class NewsKeywordOracle {
    public static void main(String[] args) {
        String[][] cases={
            {"ON","on the market"},{"ON","ON 发布财报"},{"ON","$ON rises"},
            {"ON","NYSE:ON"},{"APP","the APP update"},{"APP","APP股上涨"},
            {"AI","AI technology"},{"AI","$AI rises"},{"ARM","Arm announces chips"},
            {"V","Vanguard funds"},{"V","V.US rises"},{"SHOP","SHOP rises"},
            {"SHOP","shop online"},{"AAPL","AAPL.OQ earnings"},{"AAPL","XAAPLZ"},
            {"Apple","Apple earnings"},{"苹果","苹果发布财报"},{"腾讯控股","腾讯控股公布业绩"},
            {"HK00700","HK 700 公布业绩"},{"600519","SH600519 公布业绩"},
            {"BRK.B","BRK/B earnings"},{"Microsoft Azure","Microsoft  Azure cloud"},
            {"COST","COST earnings"},{"COST","the cost of goods"}
        };
        Base64.Encoder encoder=Base64.getEncoder();
        for(String[] c:cases) {
            boolean result=NewsKeywordMatcher.matches(c[1],Collections.singletonList(c[0]));
            System.out.println(encoder.encodeToString(c[0].getBytes(StandardCharsets.UTF_8))+"|"+
                encoder.encodeToString(c[1].getBytes(StandardCharsets.UTF_8))+"|"+result);
        }
    }
}
