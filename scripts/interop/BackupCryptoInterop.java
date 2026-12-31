package com.langlicai.portfolio;
import java.io.*;
import java.nio.file.*;
import java.util.Arrays;

public class BackupCryptoInterop {
    public static void main(String[] args) throws Exception {
        char[] password="测试备份密码-123456789".toCharArray();
        byte[] plain=new byte[150_000];
        for(int i=0;i<plain.length;i++) plain[i]=(byte)(i%251);
        Path dir=Path.of(args[1]);
        try {
            if(args[0].equals("create")) {
                try(OutputStream out=Files.newOutputStream(dir.resolve("java.llcloud"));
                    BackupEncryption.EncryptingStream cipher=new BackupEncryption.EncryptingStream(out,password)) {
                    cipher.write(plain); cipher.finish();
                }
            } else {
                try(InputStream in=Files.newInputStream(dir.resolve("swift.llcloud"));
                    BackupEncryption.DecryptingStream cipher=new BackupEncryption.DecryptingStream(in,password)) {
                    byte[] restored=cipher.readAllBytes(); cipher.verifyEnd();
                    if(!Arrays.equals(plain,restored)) throw new AssertionError("Swift -> Java mismatch");
                }
            }
        } finally { Arrays.fill(password,'\0'); }
    }
}
