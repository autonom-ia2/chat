<script setup>
import { computed } from 'vue';
import { comoOArquivoChega } from './caminhoDoPrivado';

const props = defineProps({
  message: { type: String, required: true },
  // { title, url } ou null.
  button: { type: Object, default: null },
  // { name, type, size, url } ou null.
  file: { type: Object, default: null },
  // No primeiro privado do comentário cabe uma mensagem só.
  direto: { type: Boolean, default: false },
  // O convite para seguir leva um botão para o perfil.
  perfil: { type: Boolean, default: false },
  // A bolha azul, do lado de quem manda (a prévia do jeito direto).
  azul: { type: Boolean, default: false },
  // #3489: o balão ocupa a largura toda da moldura onde está (a prévia do "Chamar no privado").
  cheio: { type: Boolean, default: false },
});
// A foto chega depois da conversa rolar: avisa para rolar de novo.
const emit = defineEmits(['carregou']);
// A mensagem do dono como a pessoa vê: o arquivo, o texto e o botão do link. O arquivo aparece na conversa quando a Meta
// mostra aquele tipo; senão, vira um botão que abre. Nada aqui é clicável: é só a prévia.
defineOptions({ inheritAttrs: false });
const KEY = 'META_ADS_COMMENTS_AI.ARQUIVO';
const chega = computed(() =>
  props.file ? comoOArquivoChega(props.file, props.direto) : null
);
const ICONE = { audio: 'i-lucide-audio-lines' };
const BOTAO =
  'flex min-h-11 w-full min-w-[12rem] items-center justify-center gap-2 rounded-xl bg-n-solid-1 px-3 text-center text-sm font-semibold text-n-slate-12';
</script>

<template>
  <div
    class="flex w-full flex-col gap-2"
    :class="azul ? 'items-end' : 'items-start'"
  >
    <img
      v-if="chega === 'image'"
      :src="file.url"
      :alt="file.name"
      data-ia-arquivo="image"
      class="max-h-48 w-auto max-w-[88%] rounded-2xl object-cover"
      @load="emit('carregou')"
    />
    <div
      v-else-if="chega === 'video'"
      data-ia-arquivo="video"
      class="relative w-[88%] overflow-hidden rounded-2xl bg-n-slate-12"
    >
      <video
        :src="file.url"
        :aria-label="file.name"
        muted
        playsinline
        preload="metadata"
        class="block aspect-video w-full object-cover"
      />
      <span
        class="absolute inset-0 m-auto flex size-12 items-center justify-center rounded-full bg-n-solid-1 text-n-slate-12"
        aria-hidden="true"
      >
        <span class="i-lucide-play size-5" />
      </span>
    </div>
    <div
      v-else-if="ICONE[chega]"
      :data-ia-arquivo="chega"
      class="flex max-w-[88%] items-center gap-3 rounded-2xl bg-n-alpha-2 px-3 py-2.5"
    >
      <span
        class="flex size-9 shrink-0 items-center justify-center rounded-lg bg-n-solid-1 text-n-slate-12"
        aria-hidden="true"
      >
        <span class="size-5" :class="ICONE[chega]" />
      </span>
      <span
        class="min-w-0 truncate text-sm font-medium leading-5 text-n-slate-12"
      >
        {{ file.name }}
      </span>
    </div>
    <div
      v-bind="$attrs"
      class="flex flex-col gap-2 rounded-2xl p-2 text-sm leading-5"
      :class="[
        cheio ? 'w-full max-w-full' : 'w-fit max-w-[88%]',
        azul
          ? 'rounded-br-md bg-n-blue-9 text-white'
          : 'rounded-bl-md bg-n-alpha-2 text-n-slate-12',
      ]"
    >
      <span class="whitespace-pre-line px-1.5 py-0.5">{{ message }}</span>
      <span v-if="chega === 'button'" data-ia-arquivo="button" :class="BOTAO">
        <span class="i-lucide-paperclip size-4 shrink-0" aria-hidden="true" />
        {{ $t(`${KEY}.OPEN`) }}
      </span>
      <span v-if="button" data-ia-mensagem-botao :class="BOTAO">
        {{ button.title }}
      </span>
      <span v-if="perfil" data-ia-mensagem-perfil :class="BOTAO">
        <span class="i-lucide-user-plus size-4 shrink-0" aria-hidden="true" />
        {{ $t('META_ADS_COMMENTS_AI.ENTREGA.PROFILE_BUTTON') }}
      </span>
    </div>
  </div>
</template>
