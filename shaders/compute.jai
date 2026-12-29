#import "Shader";

Compute_Args :: struct {
    numbers: *u64;
}

args: *Compute_Args; @root

cs_main_threadgroup_size :: u32x3.{64, 1, 1};

cs_main :: () {
    id := dispatch_thread_id();

    args.numbers[id.x] = id.x;
} @compute
