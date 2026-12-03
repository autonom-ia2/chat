<script setup>
// #3327: a lista ou os botões que chegaram, dentro do balão e depois da hora, como no app.
// A lista é "Ver opções", que abre a janela; os botões são linhas do balão (mais de 3: os 2
// primeiros e "Ver todas as opções"). Tocar numa opção não envia nada: cita a mensagem e
// escreve a opção na caixa de resposta, para a pessoa conferir. Quem só lê vê sem tocar.
import { computed, nextTick, ref, useTemplateRef } from 'vue';
import { useI18n } from 'vue-i18n';
import Icon from 'next/icon/Icon.vue';
import { useMapGetter } from 'dashboard/composables/store';
import wootConstants from 'dashboard/constants/globals';
import { LOCAL_STORAGE_KEYS } from 'dashboard/constants/localStorage';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { LocalStorage } from 'shared/helpers/localStorage';
import { emitter } from 'shared/helpers/mitt';
import { useMessageContext } from '../message/provider.js';
import JanelaDeOpcoes from './JanelaDeOpcoes.vue';
import { useConversaDaTela, useSoLeitura } from './conversaDaTela';
import { escreverOpcao } from './opcaoNaResposta';
import { opcoesRecebidas } from './opcoesRecebidas';

const { id, conversationId, contentAttributes } = useMessageContext();
const { t } = useI18n();
const soLeitura = useSoLeitura();
const conversa = useConversaDaTela();
const podeAtender = useMapGetter('canOperateConversation');

const recebidas = computed(() => opcoesRecebidas(contentAttributes?.value));
// Com o robô atendendo (pendente), a caixa só escreve nota: a opção viraria nota interna.
const comORobo = computed(
  () =>
    conversa.value?.status === wootConstants.STATUS_TYPE.PENDING &&
    conversa.value?.meta?.assignee_type === 'AgentBot'
);
const podeResponder = computed(
  () => !soLeitura.value && Boolean(podeAtender.value?.(conversa.value))
);
const tocavel = computed(() => podeResponder.value && !comORobo.value);
const aviso = computed(() => {
  if (tocavel.value) return t('CONVERSA_CANAL.OPCOES_RECEBIDAS.AVISO');
  return podeResponder.value
    ? t('CONVERSA_CANAL.OPCOES_RECEBIDAS.COM_O_ROBO')
    : t('CONVERSA_CANAL.OPCOES_RECEBIDAS.SO_VER');
});

const MAX_NO_BALAO = 3;
const cabemNoBalao = computed(
  () => recebidas.value.opcoes.length <= MAX_NO_BALAO
);
const botoes = computed(() => {
  if (recebidas.value.lista) return [];
  return cabemNoBalao.value
    ? recebidas.value.opcoes
    : recebidas.value.opcoes.slice(0, 2);
});
const abreJanela = computed(() => recebidas.value.lista || !cabemNoBalao.value);
const rotulo = computed(() => {
  if (!recebidas.value.lista) return t('CONVERSA_CANAL.MODELO.VER_TODAS');
  return recebidas.value.botao || t('CONVERSA_CANAL.MIDIA.VER_OPCOES');
});
const titulo = computed(() =>
  recebidas.value.lista
    ? rotulo.value
    : t('CONVERSA_CANAL.MODELO.TODAS_AS_OPCOES')
);

const raiz = useTemplateRef('raiz');
const abrir = useTemplateRef('abrir');
const aberta = ref(false);
const fecharJanela = async () => {
  aberta.value = false;
  await nextTick();
  abrir.value?.focus();
};

const escolher = async opcao => {
  aberta.value = false;
  LocalStorage.updateJsonStore(
    LOCAL_STORAGE_KEYS.MESSAGE_REPLY_TO,
    conversationId.value,
    id.value
  );
  emitter.emit(BUS_EVENTS.TOGGLE_REPLY_TO_MESSAGE, { responder: true });
  await nextTick();
  escreverOpcao({
    conversa: conversationId.value,
    mensagem: id.value,
    titulo: opcao.title,
  });
};

// As linhas vão de ponta a ponta do balão; com foto ou documento, a moldura dele é de 3 px.
const PONTA_A_PONTA = [
  '-ml-[9px] -mr-[7px] w-[calc(100%+16px)]',
  '[[data-bubble-name]:has([data-midia-do-whatsapp])_&]:!mx-[-3px] [[data-bubble-name]:has([data-midia-do-whatsapp])_&]:w-[calc(100%+6px)]',
  '[[data-bubble-name]:has([data-documento-do-whatsapp])_&]:!mx-[-3px] [[data-bubble-name]:has([data-documento-do-whatsapp])_&]:w-[calc(100%+6px)]',
];
const LINHA =
  'flex items-center justify-center gap-1.5 min-h-11 w-full px-3 py-2 !rounded-none last:!rounded-b-[10px] !border-0 !border-t !border-solid !border-[#0A0A0A]/10 dark:!border-white/10 text-[14.2px] font-medium text-center';
const VERDE = 'text-[#1A6B42] dark:text-[#6FD07E]';
const CINZA = 'text-[#666666] dark:text-[#A7A8A8]';
// O fundo ao passar é só do mouse: no celular ele ficava preso depois do toque.
const TOQUE =
  '[@media(hover:hover)]:hover:bg-[#0A0A0A]/5 dark:[@media(hover:hover)]:hover:bg-white/5 focus-visible:outline focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-[#1A6B42] dark:focus-visible:outline-[#6FD07E]';
</script>

<template>
  <div
    v-if="recebidas"
    ref="raiz"
    :class="PONTA_A_PONTA"
    class="flex flex-col min-w-[260px] mt-1 -mb-[8px]"
    role="group"
    :aria-label="t('CONVERSA_CANAL.OPCOES_RECEBIDAS.ROTULO')"
    data-opcoes-recebidas
  >
    <component
      :is="tocavel ? 'button' : 'div'"
      v-for="(opcao, indice) in botoes"
      :key="indice"
      :type="tocavel ? 'button' : undefined"
      :title="tocavel ? t('CONVERSA_CANAL.OPCOES_RECEBIDAS.DICA') : undefined"
      :class="[LINHA, tocavel ? [VERDE, TOQUE] : CINZA]"
      data-opcao-recebida
      @click="tocavel && escolher(opcao)"
    >
      <!-- A seta fica junto da primeira palavra, também quando o título quebra em duas linhas. -->
      <span class="min-w-0 break-words">
        <Icon
          v-if="tocavel"
          icon="i-ph-arrow-bend-up-left"
          class="inline-block size-[18px] me-0.5 align-text-bottom"
        />
        {{ opcao.title }}
      </span>
    </component>
    <button
      v-if="abreJanela"
      ref="abrir"
      type="button"
      :class="[LINHA, VERDE, TOQUE]"
      aria-haspopup="dialog"
      :aria-expanded="aberta"
      data-ver-opcoes-recebidas
      @click="aberta = true"
    >
      <Icon icon="i-ph-list-bullets" class="size-5 flex-shrink-0" />
      <span class="min-w-0 break-words">{{ rotulo }}</span>
    </button>
    <JanelaDeOpcoes
      v-if="aberta"
      :origem="raiz"
      :titulo="titulo"
      recebida
      :sections="recebidas.secoes"
      :tocavel="tocavel"
      :aviso="aviso"
      @fechar="fecharJanela"
      @escolher="escolher"
    />
  </div>
</template>
