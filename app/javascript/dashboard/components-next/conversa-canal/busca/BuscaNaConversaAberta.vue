<script setup>
// #3408 — o painel da lupa preso à conversa aberta: mostra quando a lupa desta conversa está ligada, leva a conversa até a
// mensagem tocada e começa do zero quando a tela troca de conversa. No celular, tocar num resultado fecha o painel para a
// pessoa ver a mensagem, e um botão no alto ("Voltar aos resultados") reabre a lista onde ela estava. Ele fica até ela
// trocar de conversa, reabrir a busca ou começar a escrever: sem prazo, porque ler a mensagem e as vizinhas leva tempo.
import {
  computed,
  nextTick,
  onBeforeUnmount,
  onMounted,
  ref,
  watch,
} from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useMediaQuery } from '@vueuse/core';
import { useMapGetter } from 'dashboard/composables/store';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { nomeDoContatoNaTela } from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';
import { pedirBusca } from 'dashboard/components-next/Conversation/ListaDeConversas/busca/atalhoDaBusca';
import NextButton from 'dashboard/components-next/button/Button.vue';
import PainelDaBusca from './PainelDaBusca.vue';
import { useBuscaNaConversa } from './useBuscaNaConversa';
import { useVoltarFechaPainel } from './useVoltarFechaPainel';

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const conversa = useMapGetter('getSelectedChat');
const contatoPorId = useMapGetter('contacts/getContact');
const noCelular = useMediaQuery('(max-width: 767px)');
const {
  aberta,
  conversaId,
  textoDosResultados,
  abrir,
  fechar,
  trocouDeConversa,
} = useBuscaNaConversa();

const mostrar = computed(
  () => aberta.value && conversaId.value === conversa.value?.id
);
const nomeDoContato = computed(() => {
  const contato = contatoPorId.value(conversa.value?.meta?.sender?.id);
  return nomeDoContatoNaTela(contato) || '';
});

const { sair } = useVoltarFechaPainel(
  computed(() => mostrar.value && noCelular.value),
  fechar
);

const voltar = ref(false);
const botaoVoltar = ref(null);

// Começou a escrever (a resposta, outra busca): o botão sai do caminho.
const escrevendo = alvo =>
  alvo?.isContentEditable || ['INPUT', 'TEXTAREA'].includes(alvo?.tagName);
const aoFocar = ({ target }) => {
  if (voltar.value && escrevendo(target)) voltar.value = false;
};
onMounted(() => document.addEventListener('focusin', aoFocar));
onBeforeUnmount(() => document.removeEventListener('focusin', aoFocar));

watch(
  () => conversa.value?.id,
  id => {
    voltar.value = false;
    trocouDeConversa(id);
  }
);
watch(mostrar, aberto => {
  if (aberto) voltar.value = false;
});

const ir = async messageId => {
  emitter.emit(BUS_EVENTS.SCROLL_TO_MESSAGE, {
    messageId,
    conversationId: conversa.value.id,
    marcarLida: false,
  });
  if (!noCelular.value) return;
  fechar();
  voltar.value = true;
  // O resultado tocado sumiu com o painel: o foco vai para o botão que traz a lista de volta.
  await nextTick();
  botaoVoltar.value?.querySelector('button')?.focus();
};

const voltarAosResultados = () => {
  voltar.value = false;
  abrir(conversa.value.id);
};

// A busca da lista começa com o mesmo texto; no celular, a lista volta para a tela.
const buscarEmTodas = async texto => {
  fechar();
  await sair();
  pedirBusca(texto);
  if (noCelular.value) {
    router.push({
      name: 'home',
      params: { accountId: route.params.accountId },
    });
  }
};
</script>

<template>
  <PainelDaBusca
    v-if="mostrar"
    :nome-do-contato="nomeDoContato"
    :no-celular="noCelular"
    @ir="ir"
    @buscar-em-todas="buscarEmTodas"
  />
  <div
    v-else-if="voltar"
    ref="botaoVoltar"
    data-voltar-aos-resultados
    class="absolute inset-x-0 z-20 flex justify-center px-4 pointer-events-none top-28 md:hidden"
  >
    <NextButton
      type="button"
      icon="i-lucide-arrow-left"
      :label="
        t('CONVERSA_CANAL.BUSCA.VOLTAR_AOS_RESULTADOS', {
          texto: textoDosResultados,
        })
      "
      class="min-h-11 shadow-lg pointer-events-auto max-w-full"
      slate
      @click="voltarAosResultados"
    />
  </div>
</template>
