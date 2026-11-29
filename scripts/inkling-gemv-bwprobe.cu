// Read-bandwidth probe for the LLAMA_INKLING_GEMV work (docs/inkling-moonshot.md, "Branch gemv"): how long one
// kernel takes to read N bytes once (no L2 reuse, 512 MB pool), i.e. the floor of a one-token GEMV over N bytes of
// weights, and how much of a short kernel is fixed overhead. Four kernel variants (one pass or grid-stride, 4 or 8
// 16-byte loads per thread), each launched 64 times per CUDA graph; the kernel durations come from nsys:
//
//   nvcc -O3 -arch=sm_86 -o bwprobe scripts/inkling-gemv-bwprobe.cu
//   nsys profile -t cuda --cuda-graph-trace=node -o bw ./bwprobe && nsys stats -r cuda_gpu_kern_sum bw.nsys-rep
//
// RTX 3090: 0.98 MB 2.4 us, 2.52 MB 4.15 us, 7.52 MB 9.7 us, 30 MB 35.0 us (= 1.3 us + bytes / 892 GB/s).
#include <cstdio>
#include <cstdlib>
#include <vector>
#include <cuda_runtime.h>
#define CK(x) do { cudaError_t e = (x); if (e != cudaSuccess) { printf("%s: %s\n", #x, cudaGetErrorString(e)); exit(1); } } while (0)

// each thread reads U int4 with stride blockDim*gridDim (one pass), xor-reduces, one store per block
template <int U>
__global__ void rd_plain(const int4 * __restrict__ x, int n4, int * out) {
    int acc = 0;
    const int i0 = blockIdx.x*blockDim.x*U + threadIdx.x;
    int4 v[U];
#pragma unroll
    for (int u = 0; u < U; ++u) { const int i = i0 + u*blockDim.x; v[u] = i < n4 ? __ldcs(x + i) : make_int4(0,0,0,0); }
#pragma unroll
    for (int u = 0; u < U; ++u) acc ^= v[u].x ^ v[u].y ^ v[u].z ^ v[u].w;
    if (acc == 0x12345678) out[blockIdx.x] = acc;
}
// persistent grid-stride version
template <int U>
__global__ void rd_persist(const int4 * __restrict__ x, int n4, int * out) {
    int acc = 0;
    for (int i0 = blockIdx.x*blockDim.x*U + threadIdx.x; i0 < n4; i0 += gridDim.x*blockDim.x*U) {
        int4 v[U];
#pragma unroll
        for (int u = 0; u < U; ++u) { const int i = i0 + u*blockDim.x; v[u] = i < n4 ? __ldcs(x + i) : make_int4(0,0,0,0); }
#pragma unroll
        for (int u = 0; u < U; ++u) acc ^= v[u].x ^ v[u].y ^ v[u].z ^ v[u].w;
    }
    if (acc == 0x12345678) out[blockIdx.x] = acc;
}

int main() {
    const size_t pool = 512ull << 20;
    char * buf; int * out;
    CK(cudaMalloc(&buf, pool)); CK(cudaMalloc(&out, 1 << 24));
    CK(cudaMemset(buf, 1, pool));
    cudaStream_t s; CK(cudaStreamCreate(&s));
    int nsm; CK(cudaDeviceGetAttribute(&nsm, cudaDevAttrMultiProcessorCount, 0));
    const size_t sizes[] = { 979968, 2519040, 7520256, 7520256*4 };
    for (size_t bytes : sizes) {
        const int n4 = (int) (bytes/16);
        const int nbuf = (int) (pool/bytes);
        for (int variant = 0; variant < 4; ++variant) {
            cudaGraph_t g; cudaGraphExec_t ge;
            CK(cudaStreamBeginCapture(s, cudaStreamCaptureModeGlobal));
            const int nl = 64;
            for (int l = 0; l < nl; ++l) {
                const int4 * x = (const int4 *) (buf + (size_t) (l % nbuf)*((bytes + 255)/256*256));
                switch (variant) {
                    case 0: rd_plain<4><<<(n4 + 256*4 - 1)/(256*4), 256, 0, s>>>(x, n4, out); break;
                    case 1: rd_plain<8><<<(n4 + 256*8 - 1)/(256*8), 256, 0, s>>>(x, n4, out); break;
                    case 2: rd_persist<4><<<nsm*4, 256, 0, s>>>(x, n4, out); break;
                    case 3: rd_persist<8><<<nsm*6, 128, 0, s>>>(x, n4, out); break;
                }
            }
            CK(cudaStreamEndCapture(s, &g));
            CK(cudaGraphInstantiate(&ge, g, 0));
            CK(cudaGraphLaunch(ge, s)); CK(cudaStreamSynchronize(s));
            cudaEvent_t a, b; cudaEventCreate(&a); cudaEventCreate(&b);
            cudaEventRecord(a, s);
            for (int r = 0; r < 10; ++r) CK(cudaGraphLaunch(ge, s));
            cudaEventRecord(b, s); CK(cudaEventSynchronize(b));
            float ms; cudaEventElapsedTime(&ms, a, b);
            const double us = ms*1e3/(10*nl);
            printf("bytes %9zu variant %d: %6.2f us per launch (graph), %5.0f GB/s\n", bytes, variant, us, bytes/us*1e-3);
            cudaGraphExecDestroy(ge); cudaGraphDestroy(g);
        }
    }
    return 0;
}
