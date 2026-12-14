<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import EscolhaComCaminho from './EscolhaComCaminho.vue';
import { CONVITE, DIRETO, SO_SEGUIDOR } from './caminhoDoPrivado';

// Quem recebe o privado no Instagram: todo mundo com um convite para seguir (o recomendado: a Meta aceita), só quem
// segue, ou todo mundo sem convite. Uma escolha só, com setas do teclado (radiogroup).
const props = defineProps({
  // 'both' (anúncio nas duas redes): no Facebook não dá para ver quem segue.
  network: { type: String, required: true },
});
const entrega = defineModel({ type: String, required: true });

const { t } = useI18n();
const KEY = 'META_ADS_COMMENTS_AI.ENTREGA';
const PARTES = {
  COMMENTED: 'i-lucide-message-circle',
  FOLLOWS: 'i-lucide-user-plus',
  GETS: 'i-lucide-gift',
  INVITED: 'i-lucide-user-plus',
};
const OPCOES = [
  {
    value: CONVITE,
    icon: 'i-lucide-heart-handshake',
    key: 'INVITE',
    caminho: ['COMMENTED', 'GETS', 'INVITED'],
  },
  {
    value: SO_SEGUIDOR,
    icon: 'i-lucide-lock-keyhole',
    key: 'FOLLOWERS',
    caminho: ['COMMENTED', 'FOLLOWS', 'GETS'],
  },
  {
    value: DIRETO,
    icon: 'i-lucide-send',
    key: 'DIRECT',
    caminho: ['COMMENTED', 'GETS'],
  },
];
const caminho = partes =>
  partes.map(key => ({ icon: PARTES[key], label: t(`${KEY}.PATH.${key}`) }));
const cartoes = ref([]);
const andar = (indice, passo) => {
  const novo = (indice + passo + OPCOES.length) % OPCOES.length;
  entrega.value = OPCOES[novo].value;
  cartoes.value[novo]?.$el.focus();
};
const soSeguidor = computed(() => entrega.value === SO_SEGUIDOR);
const avisoDoFacebook = computed(() => {
  if (props.network !== 'both' || entrega.value === DIRETO) return '';
  return soSeguidor.value ? 'FACEBOOK' : 'FACEBOOK_INVITE';
});
</script>

<template>
  <div class="flex flex-col gap-4">
    <div
      role="radiogroup"
      :aria-label="$t(`${KEY}.TITLE`)"
      class="flex flex-col gap-3"
    >
      <EscolhaComCaminho
        v-for="(opcao, indice) in OPCOES"
        :key="opcao.value"
        ref="cartoes"
        tipo="radio"
        :data-ia-entrega="opcao.value"
        :marcado="entrega === opcao.value"
        :tabindex="entrega === opcao.value ? 0 : -1"
        :icone="opcao.icon"
        :titulo="$t(`${KEY}.${opcao.key}.TITLE`)"
        :texto="$t(`${KEY}.${opcao.key}.TEXT`)"
        :selo="opcao.value === CONVITE ? $t(`${KEY}.RECOMMENDED`) : ''"
        :caminho="caminho(opcao.caminho)"
        @click="entrega = opcao.value"
        @keydown.down.prevent="andar(indice, 1)"
        @keydown.right.prevent="andar(indice, 1)"
        @keydown.up.prevent="andar(indice, -1)"
        @keydown.left.prevent="andar(indice, -1)"
      />
    </div>
    <div
      v-if="soSeguidor"
      data-ia-entrega-aviso
      role="status"
      class="flex items-start gap-3 rounded-xl bg-n-amber-2 p-4 text-sm leading-6 text-n-amber-12 ring-1 ring-inset ring-n-amber-6"
    >
      <span
        class="i-lucide-triangle-alert mt-1 size-4 shrink-0"
        aria-hidden="true"
      />
      <p class="m-0">{{ $t(`${KEY}.RISK`) }}</p>
    </div>
    <p
      v-if="avisoDoFacebook"
      data-ia-entrega-facebook
      class="m-0 flex items-start gap-2 text-sm leading-6 text-n-slate-11"
    >
      <span class="i-lucide-info mt-1 size-4 shrink-0" aria-hidden="true" />
      {{ $t(`${KEY}.${avisoDoFacebook}`) }}
    </p>
  </div>
</template>
