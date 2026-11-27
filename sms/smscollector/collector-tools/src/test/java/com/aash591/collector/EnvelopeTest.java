package com.aash591.collector;
import java.nio.file.*;
import java.security.*;
import java.util.zip.*;
import javax.crypto.Cipher;
import net.lingala.zip4j.model.*;
import net.lingala.zip4j.model.enums.*;
public final class EnvelopeTest {
 public static void main(String[] args) throws Exception {
  Path root=Files.createTempDirectory("collector-test-");
  try {
   KeyPairGenerator generator=KeyPairGenerator.getInstance("RSA"); generator.initialize(3072);
   KeyPair pair=generator.generateKeyPair();
   char[] password="synthetic-random-test-password".toCharArray();
   byte[] text="{\"body\":\"Test ? amount\\nSecond line\"}\n".getBytes(java.nio.charset.StandardCharsets.UTF_8);
   Path inner=root.resolve("inner.zip"), outer=root.resolve("submission.zip");
   ZipParameters params=new ZipParameters(); params.setFileNameInZip("inbox.jsonl"); params.setEncryptFiles(true); params.setEncryptionMethod(EncryptionMethod.AES); params.setAesKeyStrength(AesKeyStrength.KEY_STRENGTH_256);
   try(var zip=new net.lingala.zip4j.io.outputstream.ZipOutputStream(Files.newOutputStream(inner),password)) { zip.putNextEntry(params); zip.write(text); zip.closeEntry(); }
   byte[] wrapped=Collector.cipher(Cipher.ENCRYPT_MODE,pair.getPublic()).doFinal(new String(password).getBytes(java.nio.charset.StandardCharsets.US_ASCII));
   try(var zip=new ZipOutputStream(Files.newOutputStream(outer))) { zip.putNextEntry(new ZipEntry("password.rsa"));zip.write(wrapped);zip.closeEntry();zip.putNextEntry(new ZipEntry("inbox.zip"));Files.copy(inner,zip);zip.closeEntry(); }
   Path output=Files.createDirectory(root.resolve("output"));Collector.decrypt(outer,output,pair.getPrivate());
   if(!java.util.Arrays.equals(text,Files.readAllBytes(output.resolve("submission.jsonl")))) throw new AssertionError("Roundtrip mismatch");
   boolean rejected=false;try{Collector.decrypt(outer,output,pair.getPrivate());}catch(java.io.IOException expected){rejected=true;}if(!rejected)throw new AssertionError("Overwrite accepted");
   Path wrong=Files.createDirectory(root.resolve("wrong"));rejected=false;try{Collector.decrypt(outer,wrong,generator.generateKeyPair().getPrivate());}catch(javax.crypto.BadPaddingException expected){rejected=true;}if(!rejected)throw new AssertionError("Wrong key accepted");
   try(var files=Files.list(wrong)){if(files.count()!=0)throw new AssertionError("Failed decrypt left files");}
   System.out.println("PASS: Unicode roundtrip, no overwrite, wrong key rejection, failure cleanup");
  } finally {try(var files=Files.walk(root)){for(Path f:files.sorted(java.util.Comparator.reverseOrder()).toList())Files.delete(f);}}
 }
}
