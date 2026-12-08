<script setup>
import { computed } from 'vue';
import MensagemFinal from './MensagemFinal.vue';
import { SO_SEGUIDOR } from './caminhoDoPrivado';

// #3489: o que a pessoa recebe quando o dono toca em "Chamar no privado": a mensagem como ela vê (o texto, o botão e o arquivo
// que o dono deixou no cuidado) e a frase que vai no comentário. Tudo vem do Painel (`data`), sem pedir nada ao servidor.
// No "só para quem me segue", a primeira mensagem é o convite com o botão; a mensagem vem depois que a pessoa segue.
const props = defineProps({
  // O Painel do servidor.
  data: { type: Object, required: true },
});

const KEY = 'META_ADS_COMMENTS_AI.ON.SEND_PRIVATE.DIALOG';
const seguidor = computed(() => props.data.delivery === SO_SEGUIDOR);
const mensagem = computed(() =>
  seguidor.value ? props.data.path_texts?.opening : props.data.message
);
const botao = computed(() => {
  if (!seguidor.value) return props.data.button || null;
  const titulo = props.data.path_texts?.opening_button;
  return titulo ? { title: titulo } : null;
});
const frase = computed(() => props.data.phrases?.[0]);
</script>

<template>
  <div data-ia-private-preview class="flex flex-col gap-3">
    <p class="m-0 text-sm font-medium text-n-slate-12">
      {{ $t(`${KEY}.WILL_GET`) }}
    </p>
    <MensagemFinal
      v-if="mensagem"
      :message="mensagem"
      :button="botao"
      :file="seguidor ? null : data.file || null"
      direto
    />
    <p v-if="frase" data-ia-private-phrase class="m-0 text-sm text-n-slate-11">
      {{ $t(`${KEY}.AND_COMMENT`, { frase }) }}
    </p>
    <p v-if="data.writes" class="m-0 text-sm text-n-slate-11">
      {{ $t(`${KEY}.MAY_CHANGE`) }}
    </p>
    <p class="m-0 text-sm font-medium text-n-slate-12">
      {{ $t(`${KEY}.NO_UNDO`) }}
    </p>
  </div>
</template>
