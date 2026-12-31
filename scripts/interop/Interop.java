package com.langlicai.portfolio;
import java.nio.file.*;
import java.math.BigDecimal;
import java.util.*;
import java.security.MessageDigest;
public class Interop {
  public static void main(String[] args) throws Exception {
    Path dir=Paths.get(args[0]);
    if (args.length>1 && args[1].equals("write")) {
      Ledger.Entry e=new Ledger.Entry(UUID.randomUUID().toString(),"deposit","USD","","","测试",1798642800000L,new BigDecimal("1000"),BigDecimal.ZERO,BigDecimal.ZERO);
      Files.write(dir.resolve("android.csv"),LedgerCsv.encode(List.of(e))); return;
    }
    byte[] backup=Files.readAllBytes(dir.resolve("native.llbackup"));
    byte[] magic="LANGLICAI\002".getBytes(java.nio.charset.StandardCharsets.US_ASCII);
    if (!Arrays.equals(magic,Arrays.copyOfRange(backup,0,magic.length))) throw new Exception("magic");
    byte[] hash=Arrays.copyOfRange(backup,magic.length,magic.length+32);
    byte[] csv=Arrays.copyOfRange(backup,magic.length+32,backup.length);
    if (!MessageDigest.isEqual(hash,MessageDigest.getInstance("SHA-256").digest(csv))) throw new Exception("digest");
    List<Ledger.Entry> entries=LedgerCsv.decode(csv); Ledger.replay(entries);
    if (entries.size()!=1 || entries.get(0).amount.compareTo(new BigDecimal("1000"))!=0) throw new Exception("entries");
    System.out.println("Android CSV and backup verification passed");
  }
}
