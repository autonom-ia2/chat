<script setup>
// A janela da lista do WhatsApp, presa à esquerda da conversa e por cima dela, como no app.
// Duas telas a usam: a lista que nós enviamos (OpcoesDoWhatsapp), só de ver, com o rádio da
// opção que o cliente tocou; e a lista que chegou (#3327, OpcoesRecebidas), em que cada
// linha é um botão (`tocavel`) e o `aviso` diz o que o toque faz.
import { onMounted, useTemplateRef } from 'vue';
import { useI18n } from 'vue-i18n';
import Icon from 'next/icon/Icon.vue';

const props = defineProps({
  // De onde a janela abre: o painel da conversa é procurado acima deste elemento.
  origem: { type: Object, default: null },
  titulo: { type: String, required: true },
  sections: { type: Array, required: true },
  chosenId: { type: String, default: '' },
  // A lista que chegou não tem rádio: ninguém escolheu ainda.
  recebida: { type: Boolean, default: false },
  tocavel: { type: Boolean, default: false },
  aviso: { type: String, default: '' },
});
const emit = defineEmits(['fechar', 'escolher']);

const { t } = useI18n();
const fechar = useTemplateRef('fechar');
const janela = useTemplateRef('janela');
const alvo = props.origem?.closest('.conversation-panel')?.parentElement;

onMounted(() => fechar.value?.focus());

// A janela é modal: o Tab anda só entre os botões dela e não sai para a conversa.
const prenderFoco = evento => {
  const botoes = [...janela.value.querySelectorAll('button')];
  const passo = evento.shiftKey ? -1 : 1;
  const atual = botoes.indexOf(document.activeElement);
  botoes[(atual + passo + botoes.length) % botoes.length].focus();
};

const escolhida = option =>
  Boolean(props.chosenId) && option.id === props.chosenId;

const LINHA =
  'flex items-center gap-4 min-h-[64px] px-3 py-3 rounded-[10px] hover:bg-[#F4F2F3] dark:hover:bg-white/5';
const TOQUE =
  'w-full !text-start focus-visible:outline focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-[#1A6B42] dark:focus-visible:outline-[#6FD07E]';
</script>

<template>
  <Teleport v-if="alvo" :to="alvo">
    <div
      class="absolute inset-0 z-40 bg-[#000]/35"
      data-fundo-da-lista
      @click="emit('fechar')"
    />
    <div
      ref="janela"
      role="dialog"
      aria-modal="true"
      :aria-label="titulo"
      class="absolute z-50 top-3 bottom-3 ltr:left-3 rtl:right-3 w-[417px] max-w-[calc(100%-24px)] flex flex-col overflow-hidden rounded-[24px] bg-white dark:bg-[#242626] shadow-[0_4px_24px_rgba(0,0,0,0.2)]"
      data-janela-da-lista
      @keydown.esc="emit('fechar')"
      @keydown.tab.prevent="prenderFoco"
    >
      <div class="flex items-center gap-[22px] h-16 px-6 flex-shrink-0">
        <button
          ref="fechar"
          type="button"
          class="grid place-content-center size-11 -ms-2.5 rounded-full text-[#0A0A0A] dark:text-[#FAFAFA] hover:bg-[#000]/5 dark:hover:bg-white/5"
          :aria-label="t('CONVERSA_CANAL.MIDIA.FECHAR')"
          @click="emit('fechar')"
        >
          <Icon icon="i-ph-x" class="size-6" />
        </button>
        <span class="text-[16px] text-[#0A0A0A] dark:text-[#FAFAFA]">
          {{ titulo }}
        </span>
      </div>
      <p
        v-if="aviso"
        class="flex-shrink-0 m-0 mx-6 mb-2 text-[14px] leading-[20px] text-[#666666] dark:text-[#A7A8A8]"
        data-aviso-da-lista
      >
        {{ aviso }}
      </p>
      <div class="flex-1 overflow-y-auto px-3 pb-4">
        <div
          v-for="(section, indice) in sections"
          :key="indice"
          :role="section.title ? 'group' : undefined"
          :aria-label="section.title || undefined"
        >
          <div
            v-if="section.title && sections.length > 1"
            aria-hidden="true"
            class="px-3 pt-5 pb-4 text-[13px] font-medium text-[#666666] dark:text-[#A7A8A8]"
          >
            {{ section.title }}
          </div>
          <ul>
            <li
              v-for="(option, linha) in section.options"
              :key="linha"
              :class="tocavel ? '' : LINHA"
              data-option-row
            >
              <component
                :is="tocavel ? 'button' : 'div'"
                :type="tocavel ? 'button' : undefined"
                :class="tocavel ? [LINHA, TOQUE] : 'contents'"
                @click="tocavel && emit('escolher', option)"
              >
                <span class="block flex-1 min-w-0">
                  <span
                    class="block text-[16px] leading-[24px] text-[#0A0A0A] dark:text-[#FAFAFA] break-words"
                  >
                    {{ option.title }}
                  </span>
                  <span
                    v-if="option.description"
                    class="block text-[13px] leading-[18px] text-[#666666] dark:text-[#A7A8A8] break-words"
                  >
                    {{ option.description }}
                  </span>
                </span>
                <Icon
                  v-if="tocavel"
                  icon="i-ph-arrow-bend-up-left"
                  class="size-5 flex-shrink-0 text-[#1A6B42] dark:text-[#6FD07E]"
                />
                <span
                  v-else-if="!recebida"
                  class="grid place-content-center size-5 flex-shrink-0 rounded-full border-2"
                  :class="
                    escolhida(option)
                      ? 'border-[#0A0A0A] dark:border-[#FAFAFA]'
                      : 'border-[#8C8C8C]'
                  "
                  :aria-label="
                    escolhida(option)
                      ? t('CONVERSA_CANAL.MIDIA.ESCOLHIDA')
                      : undefined
                  "
                >
                  <span
                    v-if="escolhida(option)"
                    class="size-2.5 rounded-full bg-[#0A0A0A] dark:bg-[#FAFAFA]"
                  />
                </span>
              </component>
            </li>
          </ul>
        </div>
      </div>
    </div>
  </Teleport>
</template>
