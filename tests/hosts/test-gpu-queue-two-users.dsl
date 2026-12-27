gpu_device(test-gpu-queue-two-users) = "/sys/gpu"
select {
  gpu_queue(test-gpu-queue-two-users, alice)
  gpu_queue(test-gpu-queue-two-users, bob)
}
