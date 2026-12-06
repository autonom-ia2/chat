<script setup>
import { useI18n } from 'vue-i18n';
import EscolhaComCaminho from './EscolhaComCaminho.vue';
import QuemResponde from './QuemResponde.vue';
import { NO_COMENTARIO, NO_PRIVADO } from './quemResponde';

// O primeiro passo do cuidado: responder no comentário, chamar no privado ou os dois, e quem escreve as respostas.
const props = defineProps({
  // Quem responde em cada rede, e os agentes que podem responder (QuemResponde).
  redes: { type: Array, default: () => [] },
  agentes: { type: Array, default: () => [] },
  criado: { type: Number, default: null },
  // Na Página sem a permissão da Meta, o privado fica à vista, com o que falta, e não dá para marcar.
  privadoLiberado: { type: Boolean, default: true },
  // #3442: para "Mudar o que o agente sabe" (QuemResponde).
  onde: { type: String, default: 'post' },
  comArquivo: { type: Boolean, default: false },
});
const emit = defineEmits(['criar', 'soPrivado', 'soDeste']);
const modos = defineModel({ type: Array, required: true });
const escolhido = defineModel('escolhido', { type: Number, default: null });

const { t } = useI18n();
const KEY = 'META_ADS_COMMENTS_AI.MODO';
const OPCOES = [
  {
    value: NO_COMENTARIO,
    key: 'COMMENT',
    icon: 'i-lucide-message-circle-reply',
    caminho: [
      { icon: 'i-lucide-message-circle', key: 'ASKS' },
      { icon: 'i-lucide-message-circle-reply', key: 'ANSWERED' },
    ],
  },
  {
    value: NO_PRIVADO,
    key: 'PRIVATE',
    icon: 'i-lucide-send',
    caminho: [
      { icon: 'i-lucide-message-circle', key: 'COMMENTS' },
      { icon: 'i-lucide-send', key: 'CALLED' },
    ],
  },
];
const caminho = partes =>
  partes.map(({ icon, key }) => ({ icon, label: t(`${KEY}.PATH.${key}`) }));
const travado = valor => valor === NO_PRIVADO && !props.privadoLiberado;
const marcar = valor => {
  modos.value = modos.value.includes(valor)
    ? modos.value.filter(item => item !== valor)
    : [...modos.value, valor];
};
</script>

<template>
  <div class="flex flex-col gap-3">
    <EscolhaComCaminho
      v-for="opcao in OPCOES"
      :key="opcao.value"
      :data-ia-modo="opcao.value"
      :marcado="modos.includes(opcao.value)"
      :icone="opcao.icon"
      :titulo="$t(`${KEY}.${opcao.key}.TITLE`)"
      :texto="
        $t(`${KEY}.${opcao.key}.${travado(opcao.value) ? 'SOON' : 'TEXT'}`)
      "
      :disabled="travado(opcao.value)"
      :caminho="caminho(opcao.caminho)"
      @click="marcar(opcao.value)"
    />
    <p
      v-if="!modos.length"
      data-ia-modo-nada
      role="status"
      class="m-0 text-sm font-medium text-n-amber-11"
    >
      {{ $t(`${KEY}.NONE`) }}
    </p>
    <QuemResponde
      v-else-if="redes.length"
      v-model="escolhido"
      :redes="redes"
      :agentes="agentes"
      :criado="criado"
      :no-comentario="modos.includes(NO_COMENTARIO)"
      :no-privado="modos.includes(NO_PRIVADO)"
      :privado-liberado="privadoLiberado"
      :onde="onde"
      :com-arquivo="comArquivo"
      @criar="emit('criar')"
      @so-privado="emit('soPrivado')"
      @so-deste="emit('soDeste')"
    />
  </div>
</template>
