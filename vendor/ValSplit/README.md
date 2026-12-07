# ValSplit

Hsm includes ValSplit as `Hsm.ValSplit`. The two files in `src/` and the
Apache 2.0 license are copied verbatim from `feeee092dc6eec72876cd595bf52e76954389de4`.
That revision adds Darryl Gamroth’s Julia 1.13 package-image lookup fix to
ValSplit v0.1.3 by Xuan and contributors. It records the complete set of
matching methods so that dispatch code survives loading an image containing
both a specific handler and a fallback. [Upstream ValSplit v0.1.3](https://github.com/ztangent/ValSplit.jl/tree/028d7d62d34efe2b5251d34d727dc158df676900)
