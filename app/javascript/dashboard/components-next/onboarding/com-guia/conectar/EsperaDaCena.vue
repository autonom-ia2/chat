<script setup>
defineProps({ texto: { type: String, required: true } });
</script>

<template>
  <p
    role="status"
    class="mb-0 flex items-center gap-2 text-[0.9375rem] text-n-slate-11"
  >
    <span
      class="size-2.5 shrink-0 rounded-full bg-n-teal-9 motion-safe:animate-pulse"
      aria-hidden="true"
    />
    {{ texto }}
  </p>
</template>
