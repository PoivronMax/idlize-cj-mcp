## CBG SDK 处理与生成流程（Mermaid 图）

### 整体数据流：从原始 SDK 到 ArkTS / TS 两套 patched SDK

```mermaid
flowchart TD
    A[interface_sdk-js<br/>原始 SDK 仓库] --> B[runner sdk 命令]

    subgraph Runner[runner sdk interface_sdk-js sdk-patched-arkts sdk-patched]
        B --> C[复制到 cloned-sdk<br/>并应用 patches/*.patch]
        C --> D[handleApiFiles.js<br/>--type ets2 --output sdk-patched-arkts]
        C --> E[handleApiFiles.js<br/>--type ets  --output sdk-patched]
        D --> F[arkui_transformer<br/>处理 @internal ArkUI 组件]
    end

    F --> G[sdk-patched-arkts<br/>/api/*.d.ets 为主<br/>偏 ArkTS 视角]
    E --> H[sdk-patched<br/>/api/*.d.ts 为主<br/>偏 TypeScript 视角]

    subgraph HAF[handleApiFiles.js 内部选择逻辑（简化）]
        direction TB
        X[扫描 rootPath 下所有<br/>.d.ts / .d.ets / .static.d.ets] --> Y{当前文件后缀?}

        Y -->|.d.ts| Y1[检查是否存在<br/>对应 .d.ets / .static.d.ets]
        Y -->|.d.ets| Y2[检查是否存在<br/>对应 .d.ts / .static.d.ets]
        Y -->|.static.d.ets| Y3[仅在 ets2 时参与输出]

        %% type = ets（生成 sdk-patched）
        Y1 -->|type = ets| O1[优先使用 .d.ts<br/>写入 sdk-patched]
        Y2 -->|type = ets 且无 .d.ts/static| O2[用纯 .d.ets 补TS缺口<br/>写入 sdk-patched]

        %% type = ets2（生成 sdk-patched-arkts）
        Y1 -->|type = ets2 且无 .d.ets/static| O3[兜底使用 .d.ts<br/>写入 sdk-patched-arkts]
        Y2 -->|type = ets2 且无 .d.ts| O4[优先使用 .d.ets<br/>写入 sdk-patched-arkts]
        Y3 -->|type = ets2| O5[使用 .static.d.ets<br/>生成 1.2 带 @arkts 标签声明]

        O1 --> Z1[输出到 sdk-patched/api/...]
        O2 --> Z1
        O3 --> Z2[输出到 sdk-patched-arkts/api/...]
        O4 --> Z2
        O5 --> Z2
    end

    G -.etsgen --ets2idl .-> I[IDL 文件<br/>etsgen/out/idl]
    H -.其它工具 / 兼容用途 .-> J[TS 生态 / 检查等]
```

### 关键差异总结（文字版）

- **sdk-patched-arkts**：以 ArkTS 声明（`.d.ets`）为主，`--type ets2` 路径，给 `etsgen --ets2idl` 用来生成 IDL。  
- **sdk-patched**：以 TypeScript 声明（`.d.ts`）为主，`--type ets` 路径，更多服务 TS 视角和兼容场景。  
- `handleApiFiles.js` 会根据是否存在对应的 `.d.ts / .d.ets / .static.d.ets`，在两条路径下做不同选择，上图给的是整体决策骨架。


