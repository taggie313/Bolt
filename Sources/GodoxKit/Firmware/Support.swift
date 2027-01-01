import Foundation

public enum Support: String, Sendable {
    case verified, experimental, unsupported

    public static func tier(_ model: String) -> Support {
        if model == "iT32" || model == "iT30ProS" { return .verified }
        return trials[model] == nil ? .unsupported : .experimental
    }

    // Exact reviewed containers. Only V1.17 has also been tested on a flash.
    static let it32Images = [
        "V1.16": "e7d774260c764062971432ba7958975de9a49c4385f205a7f75ae8699cdae7dc",
        "V1.17": "3d358b8f83f4a63913e159293ece74476895073d04d7949a26621e233c1fe844",
        "V1.18": "34667d1b2b9dabad7b368cd8c711ad56520b327eddf34e76273cef9985705dc2"
    ]

    public static func eligible(_ model: String, version: String) -> Bool {
        if model == "iT32" { return it32Images[version] != nil }
        if model == "iT30ProS" { return version == "V1.07" }
        return trials[model]?.version == version
    }

    // Exact Godox G3 downloads inspected 2026-12-31. No family or prefix matching.
    public static let trials: [String: (version: String, hash: String)] = [
        "V480C": ("V1.03", "eb699a6e9b91036d2f28fcf7d45581d9f404d4a2025b274384f5ecb55eb47618"),
        "V480N": ("V1.04", "05c99d39df6b06c7f3918e2ce8be678ed4525069e38ccca29375050e8a4c2e37"),
        "V480S": ("V1.03", "5697f2778c237750ba16f6c5020090ceda26f31c859f133f900abdc52ce727ae"),
        "V480F": ("V1.03", "84ca232f50a62ceb2d9b24017a3b447a7154bf63f6461ef546a30a6b29077ebf"),
        "V480O": ("V1.03", "8363b98b347953716bbdaf331ec6873111012082139eee78f443708222ce358d"),
        "V1midC": ("V1.00", "a82320ffafa36549e1f56a0344cf194521f09160dd87bc652bab46f290f10eba"),
        "V1midN": ("V1.01", "438f775317fb48c194eba8f2d572f62df660b23ecef0ce7bd56a032e0375a074"),
        "V1midS": ("V1.00", "96491c39ad8acf3fbc0d0a33dda2130cdb83057a7b4adaf6a026a0cdb66cceff"),
        "V1midF": ("V1.00", "1edf59064f0da03bc9d4c0bd01582059cabdf48e95413be58e32c61f904564d6"),
        "V1midO": ("V1.00", "fa8bba2b8169360b43f34d2383349e3690028ab52217e1237d89cd9ce92a217a"),
        "iT30ProC": ("V1.02", "2d52743d84fe6f23eb4fefae8a426e56eeee9b1ec02ce28e84df06da26e36bed"),
        "iT30ProN": ("V1.02", "a6920833d267834e7ff41f537ce8b897bab47234013731ae79b4affcbf41847e"),
        "iT30ProF": ("V1.02", "ab5ff861068a9e12b114a1c8bfac944b582773305b32876a3970fc883385525a"),
        "iT30ProO": ("V1.01", "e79a76931020e9ac15b10fe73706ff32571db577d284ad2bc08e2ca25347e8d1"),
        "iT30ProL": ("V1.01", "c2ff69653a063d888b77bea478fd56461832b020e82600b18c6c935224d06820"),
        "iT32R": ("V1.02", "42292e1dc1b80e85564af0d586e7eab08a2c671a1c4a756e5d561f5b1a4ddb13"),
    ]
}
