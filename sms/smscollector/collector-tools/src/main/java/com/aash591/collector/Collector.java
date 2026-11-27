package com.aash591.collector;
import java.nio.file.*;
import java.security.*;
import java.security.spec.*;
import javax.crypto.*;
import javax.crypto.spec.*;
import java.util.*;
import java.io.*;
import net.lingala.zip4j.ZipFile;

public final class Collector {
    static Cipher cipher(int mode, Key key) throws Exception {
        Cipher c = Cipher.getInstance("RSA/ECB/OAEPPadding");
        c.init(mode, key, new OAEPParameterSpec("SHA-256", "MGF1", MGF1ParameterSpec.SHA256, PSource.PSpecified.DEFAULT));
        return c;
    }
    public static void main(String[] args) throws Exception {
        if (args.length == 3 && args[0].equals("keygen")) {
            Path secret = Path.of(args[1]), pub = Path.of(args[2]);
            if (Files.exists(secret) || Files.exists(pub)) throw new IOException("Key exists; refusing to replace it");
            KeyPairGenerator gen = KeyPairGenerator.getInstance("RSA"); gen.initialize(3072);
            KeyPair pair = gen.generateKeyPair();
            Files.createDirectories(secret.toAbsolutePath().getParent());
            Files.createDirectories(pub.toAbsolutePath().getParent());
            Files.write(secret, pair.getPrivate().getEncoded(), StandardOpenOption.CREATE_NEW);
            Files.write(pub, pair.getPublic().getEncoded(), StandardOpenOption.CREATE_NEW);
            System.out.println("Collector key created. Back up the private key once."); return;
        }
        if (args.length != 4 || !args[0].equals("decrypt"))
            throw new IllegalArgumentException("keygen PRIVATE PUBLIC | decrypt PRIVATE INPUT_FOLDER OUTPUT_FOLDER");
        PrivateKey key = KeyFactory.getInstance("RSA").generatePrivate(new PKCS8EncodedKeySpec(Files.readAllBytes(Path.of(args[1]))));
        Path input = Path.of(args[2]), output = Path.of(args[3]); Files.createDirectories(output);
        int failures = 0, successes = 0;
        try (var paths = Files.list(input)) {
            for (Path path : paths.filter(f -> f.getFileName().toString().endsWith(".zip")).sorted().toList()) {
                try { decrypt(path, output, key); successes++; System.out.println("OK " + path.getFileName()); }
                catch (Exception e) { failures++; System.err.println("FAILED " + path.getFileName() + ": " + e.getClass().getSimpleName()); }
            }
        }
        System.out.println(successes + " decrypted; " + failures + " failed.");
        if (failures > 0) System.exit(1);
    }
    static void decrypt(Path source, Path output, PrivateKey key) throws Exception {
        Path target = output.resolve(source.getFileName().toString().replaceFirst("\\.zip$", "") + ".jsonl");
        if (Files.exists(target)) throw new IOException("Output already exists");
        Path encrypted = Files.createTempFile(output, "encrypted-", ".zip");
        Path plain = Files.createTempFile(output, "incomplete-", ".tmp");
        char[] password = null;
        try {
            try (java.util.zip.ZipFile outer = new java.util.zip.ZipFile(source.toFile())) {
                if (outer.size() != 2) throw new IOException("Invalid envelope");
                var wrapped = outer.getEntry("password.rsa"); var inbox = outer.getEntry("inbox.zip");
                if (wrapped == null || inbox == null) throw new IOException("Invalid envelope");
                byte[] wrappedBytes;
                try (InputStream in = outer.getInputStream(wrapped)) { wrappedBytes = in.readNBytes(385); }
                if (wrappedBytes.length != 384) throw new IOException("Invalid wrapped key");
                byte[] secret = cipher(Cipher.DECRYPT_MODE, key).doFinal(wrappedBytes);
                password = new String(secret, java.nio.charset.StandardCharsets.US_ASCII).toCharArray(); Arrays.fill(secret, (byte)0);
                try (InputStream in = outer.getInputStream(inbox); OutputStream out = Files.newOutputStream(encrypted)) { copyBounded(in, out); }
            }
            try (ZipFile zip = new ZipFile(encrypted.toFile(), password)) {
                var headers = zip.getFileHeaders();
                if (headers.size() != 1 || !headers.get(0).getFileName().equals("inbox.jsonl") || !headers.get(0).isEncrypted()) throw new IOException("Invalid inbox archive");
                try (InputStream in = zip.getInputStream(headers.get(0)); OutputStream out = Files.newOutputStream(plain)) { copyBounded(in, out); }
            }
            Files.move(plain, target);
        } finally {
            if (password != null) Arrays.fill(password, '\0');
            Files.deleteIfExists(encrypted); Files.deleteIfExists(plain);
        }
    }
    static void copyBounded(InputStream in, OutputStream out) throws IOException {
        byte[] b = new byte[32768]; long total = 0; int n;
        while ((n = in.read(b)) != -1) { total += n; if (total > 512L * 1024 * 1024) throw new IOException("Archive exceeds 512 MiB limit"); out.write(b, 0, n); }
    }
}
