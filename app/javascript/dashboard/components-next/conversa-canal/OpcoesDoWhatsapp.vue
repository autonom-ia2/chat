<script setup>
// Opções (#1473) na conversa com a cara do WhatsApp (#1702), como no WhatsApp Web:
// até 3 opções são linhas de botão dentro do balão, com a seta de resposta; mais que
// isso é "Ver opções", que abre a janela da lista presa à esquerda da conversa. A
// opção que o cliente tocou leva o visto (botão) ou o rádio marcado (lista). Com uma
// seção só, a janela não repete o título dela (teste do Rodrigo em 17/10, conta 16).
import { nextTick, ref, useTemplateRef } from 'vue';
import { useI18n } from 'vue-i18n';
import Icon from 'next/icon/Icon.vue';
import BaseBubble from '../message/bubbles/Base.vue';
import FormattedContent from '../message/bubbles/Text/FormattedContent.vue';
import MessageMeta from '../message/MessageMeta.vue';
import { useMessageContext } from '../message/provider.js';
import JanelaDeOpcoes from './JanelaDeOpcoes.vue';
import { classesDaHora } from './visualWhatsapp';

const props = defineProps({
  header: { type: String, default: '' },
  footer: { type: String, default: '' },
  isList: { type: Boolean, default: false },
  listButton: { type: String, default: '' },
  options: { type: Array, required: true },
  sections: { type: Array, required: true },
  chosenId: { type: String, default: '' },
  chosenLine: { type: String, default: '' },
});

const { t } = useI18n();
const { content } = useMessageContext();
const raiz = useTemplateRef('raiz');
const abrir = useTemplateRef('abrir');
const listaAberta = ref(false);
// A hora fica dentro do balão, acima dos botões, como no app.
const HORA = classesDaHora({ variante: 'agent', nomeDoBalao: '' });

// Ao fechar, o foco volta para "Ver opções", de onde a pessoa saiu.
const fecharLista = async () => {
  listaAberta.value = false;
  await nextTick();
  abrir.value?.focus();
};
const escolhida = option =>
  Boolean(props.chosenId) && option.id === props.chosenId;

// Botão do balão (resposta e "Ver opções"): linha de ponta a ponta, texto verde no meio.
const LINHA_DO_BALAO =
  'flex items-center justify-center gap-1.5 w-[calc(100%+18px)] -mx-[9px] min-h-[42px] px-3 border-t border-[#0A0A0A]/10 dark:border-white/10 text-[#1A6B42] dark:text-[#6FD07E] text-[14.2px] font-medium';
</script>

<template>
  <div ref="raiz" class="w-[320px] max-w-full" data-opcoes-do-whatsapp>
    <BaseBubble
      class="!px-[9px] !pt-[6px] !pb-0 text-[14.2px] leading-[19px]"
      data-bubble-name="rich-options"
      hide-meta
    >
      <span class="sr-only">{{ t('RICH_MESSAGE.OPTIONS.MIRROR') }}</span>
      <div v-if="header" class="font-semibold break-words">{{ header }}</div>
      <FormattedContent v-if="content" :content="content" />
      <div
        v-if="footer"
        class="text-[13px] text-[#666666] dark:text-[#A7A8A8] break-words"
      >
        {{ footer }}
      </div>
      <div
        v-if="chosenLine"
        class="mt-1 text-xs text-[#666666] dark:text-[#A7A8A8] break-words"
      >
        {{ chosenLine }}
      </div>
      <MessageMeta :class="HORA" class="pb-1" />
      <button
        v-if="isList"
        ref="abrir"
        type="button"
        :class="LINHA_DO_BALAO"
        aria-haspopup="dialog"
        :aria-expanded="listaAberta"
        data-abrir-lista
        @click="listaAberta = true"
      >
        <Icon icon="i-ph-list-bullets" class="size-5" />
        {{ listButton || t('CONVERSA_CANAL.MIDIA.VER_OPCOES') }}
      </button>
      <template v-else>
        <div
          v-for="(option, index) in options"
          :key="index"
          :class="LINHA_DO_BALAO"
          data-option-button
        >
          <Icon
            :icon="
              escolhida(option) ? 'i-ph-check-bold' : 'i-ph-arrow-bend-up-left'
            "
            class="size-[18px] flex-shrink-0"
          />
          <span class="min-w-0 break-words">{{ option.title }}</span>
        </div>
      </template>
    </BaseBubble>

    <JanelaDeOpcoes
      v-if="listaAberta"
      :origem="raiz"
      :titulo="listButton || t('CONVERSA_CANAL.MIDIA.VER_OPCOES')"
      :sections="sections"
      :chosen-id="chosenId"
      @fechar="fecharLista"
    />
  </div>
</template>
