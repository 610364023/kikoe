package com.ryanheise.just_audio;

/**
 * 跨模块共享的声道合并开关状态（不暴露 Media3 类型给 app 模块）。
 */
public final class MonoChannelConfig {
    private static volatile boolean enabled = false;

    private MonoChannelConfig() {}

    public static void setEnabled(boolean value) {
        enabled = value;
    }

    public static boolean isEnabled() {
        return enabled;
    }
}
