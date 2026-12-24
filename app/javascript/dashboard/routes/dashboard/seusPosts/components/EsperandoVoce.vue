<script setup>
import Button from 'dashboard/components-next/button/Button.vue';

// Seus posts (F2, #2305): quantas pessoas esperam resposta, em quantos posts, e o botão que mostra só esses posts.
defineProps({
  pessoas: { type: Number, required: true },
  posts: { type: Number, required: true },
  // Algum post com mais de 50 comentários: a soma é "pelo menos", e a faixa diz "ou mais".
  ouMais: { type: Boolean, default: false },
  // Já está vendo só quem espera: o botão sai.
  vendo: { type: Boolean, default: false },
});
const emit = defineEmits(['ver']);
</script>

<template>
  <div
    data-seus-posts-atencao
    class="flex flex-col gap-3 rounded-2xl bg-n-amber-2 px-5 py-4 ring-1 ring-inset ring-n-amber-5 sm:flex-row sm:items-center sm:justify-between sm:px-6"
  >
    <p
      class="m-0 flex items-center gap-3 text-base font-semibold text-n-slate-12"
    >
      <span
        class="grid size-10 shrink-0 place-items-center rounded-xl bg-n-amber-4 text-n-amber-11"
        aria-hidden="true"
      >
        <span class="i-lucide-message-circle-question size-5" />
      </span>
      {{
        $t(
          ouMais
            ? 'SEUS_POSTS.ATTENTION.TEXT_OR_MORE'
            : 'SEUS_POSTS.ATTENTION.TEXT',
          {
            count: pessoas,
            posts: $t('SEUS_POSTS.ATTENTION.POSTS', { count: posts }, posts),
          },
          pessoas
        )
      }}
    </p>
    <Button
      v-if="!vendo"
      data-seus-posts-ver-esperando
      :label="$t('SEUS_POSTS.ATTENTION.SEE')"
      class="!min-h-11 shrink-0 !rounded-xl max-sm:w-full"
      @click="emit('ver')"
    />
  </div>
</template>
