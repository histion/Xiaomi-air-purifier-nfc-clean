package cn.histion.filterreset;

import java.security.MessageDigest;
import java.util.Locale;

/** 小米空气净化器滤芯（NTAG213）协议实现。协议来源：社区逆向工程（Flamingo-tech 等）。 */
public final class XiaomiFilterProtocol {

    private XiaomiFilterProtocol() {}

    /** 密码派生：SHA-1(UID) 后按 (h[0]+偏移)%20 取 4 字节。 */
    public static byte[] derivePassword(byte[] uid) {
        MessageDigest md;
        try {
            md = MessageDigest.getInstance("SHA-1");
        } catch (Exception e) {
            throw new RuntimeException(e);
        }
        byte[] h = md.digest(uid);
        int b0 = h[0] & 0xFF;
        return new byte[] { h[b0 % 20], h[(b0 + 5) % 20], h[(b0 + 13) % 20], h[(b0 + 17) % 20] };
    }

    /** PWD_AUTH 认证指令（0x1B + 密码）。 */
    public static byte[] pwdAuthCommand(byte[] password) {
        byte[] cmd = new byte[5];
        cmd[0] = (byte) 0x1B;
        System.arraycopy(password, 0, cmd, 1, 4);
        return cmd;
    }

    /** READ 指令（0x30 + 页号），返回该页起连续 4 页共 16 字节。 */
    public static byte[] readCommand(int page) {
        return new byte[] {(byte) 0x30, (byte) page};
    }

    /** WRITE 指令（0xA2 + 页号 + 4 字节数据）。 */
    public static byte[] writeCommand(int page, byte[] data) {
        if (data.length != 4) throw new IllegalArgumentException("一页必须恰好 4 字节");
        byte[] cmd = new byte[6];
        cmd[0] = (byte) 0xA2;
        cmd[1] = (byte) page;
        System.arraycopy(data, 0, cmd, 2, 4);
        return cmd;
    }

    /** 重置指令：第 8 页写零。 */
    public static byte[] resetCommand() {
        return writeCommand(8, new byte[] {0, 0, 0, 0});
    }

    /** 小端 uint32 解码使用计数器。 */
    public static int decodeCounter(byte[] page8) {
        return (page8[0] & 0xFF) | ((page8[1] & 0xFF) << 8)
                | ((page8[2] & 0xFF) << 16) | ((page8[3] & 0xFF) << 24);
    }

    /** 产品代号：第 4 页后 2 字节 + 第 5 页后 2 字节的 ASCII（如 AP11）。 */
    public static String decodeProductCode(byte[] p4, byte[] p5) {
        StringBuilder sb = new StringBuilder();
        int[] idx = {2, 3};
        for (byte[] p : new byte[][] {p4, p5}) {
            for (int i : idx) {
                int b = p[i] & 0xFF;
                sb.append((b >= 0x20 && b < 0x7F) ? (char) b : '?');
            }
        }
        return sb.toString();
    }

    public static String hex(byte[] bytes) {
        StringBuilder sb = new StringBuilder();
        for (byte b : bytes) sb.append(String.format(Locale.US, "%02X", b));
        return sb.toString();
    }

    /** 真机校验过的黄金向量（UID → PWD）。 */
    private static final String[][] GOLDEN = {
            {"04A03CAA1E7080", "CD91AFCC"},
            {"04112233445566", "EC9805C8"},
            {"0404D972BA6C81", "103AF4A2"},
            {"047FD6E2EA6C80", "7D295EE7"},
            {"04FA3CAA1E7080", "95BF2720"},
    };

    /** 自检：全部通过返回 true。 */
    public static boolean verifyGoldenVectors() {
        for (String[] g : GOLDEN) {
            byte[] uid = hexToBytes(g[0]);
            if (!hex(derivePassword(uid)).equals(g[1])) return false;
        }
        return true;
    }

    public static byte[] hexToBytes(String hexStr) {
        String s = hexStr.replaceAll("[^0-9a-fA-F]", "");
        if (s.length() != 14) throw new IllegalArgumentException("UID 必须是 7 字节");
        byte[] out = new byte[7];
        for (int i = 0; i < 7; i++) {
            out[i] = (byte) Integer.parseInt(s.substring(i * 2, i * 2 + 2), 16);
        }
        return out;
    }
}
