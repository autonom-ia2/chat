<script setup>
defineProps({ rotulo: { type: String, required: true } });
</script>

<template>
  <button
    type="button"
    class="min-h-11 rounded-lg p-0 text-start text-base font-medium text-n-blue-11 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
  >
    {{ rotulo }}
  </button>
</template>
