<script setup>
// As ações do cartão na ligação feita pelo atendente (#3509). O objetivo é falar com o cliente: todo "não falou"
// leva a Mandar mensagem (o texto pronto vai para a caixa de escrever, nada sai sozinho) ou Tentar de novo. Um botão
// principal por cartão, sempre azul; Fechar fica discreto. Emite `acao` com o nome do que a pessoa escolheu.
import { computed, nextTick, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import NextButton from 'dashboard/components-next/button/Button.vue';
import {
  ESTADOS,
  CHAMANDO_O_CLIENTE,
  SEM_RESPOSTA,
  PROBLEMA_NO_MICROFONE,
} from './estados';
import { mensagemChega, outraEmCurso, soModelo } from './saidaDaLigacao';

const props = defineProps({
  estado: { type: String, required: true },
  // { podeReconectar, hibrido, mensagemSai, temModelo, outra }
  saida: { type: Object, required: true },
});

const emit = defineEmits(['acao']);

const { t } = useI18n();
const tx = chave => t(`LIGACAO_NO_PAINEL.CARTAO.${chave}`);

const e = computed(() => props.estado);
const cancela = computed(
  () =>
    e.value === ESTADOS.ABRINDO_MICROFONE ||
    CHAMANDO_O_CLIENTE.includes(e.value)
);
const semResposta = computed(() => SEM_RESPOSTA.includes(e.value));
// Mandar mensagem e Tentar de novo: o cliente não atendeu, o microfone falhou, o motor falhou ou a ligação caiu.
const falaOuTenta = computed(
  () =>
    semResposta.value ||
    PROBLEMA_NO_MICROFONE.includes(e.value) ||
    [ESTADOS.NAO_LIGOU, ESTADOS.CAIU, ESTADOS.SEM_SOM].includes(e.value)
);
const BOTAO = '!h-11';

// Chegou um resultado: o foco vai para o primeiro botão (teclado e leitor de tela não ficam no cabeçalho).
const raiz = ref(null);
watch(
  e,
  () => {
    if (cancela.value) return;
    nextTick(() => raiz.value?.querySelector('button')?.focus());
  },
  { immediate: true }
);
</script>

<template>
  <div ref="raiz" class="flex flex-col gap-2">
    <NextButton
      v-if="cancela"
      :label="tx('SAIDA.CANCELAR')"
      icon="i-ph-phone-x-bold"
      ruby
      faded
      lg
      :class="BOTAO"
      @click="emit('acao', 'cancelar')"
    />

    <template v-else-if="falaOuTenta">
      <NextButton
        :label="tx('SAIDA.MANDAR_MENSAGEM')"
        icon="i-ph-chat-circle-text-bold"
        :color="semResposta ? 'blue' : 'slate'"
        :variant="semResposta ? 'solid' : 'faded'"
        lg
        :class="[BOTAO, semResposta ? 'order-first' : 'order-last']"
        @click="emit('acao', 'escrever')"
      />
      <NextButton
        :label="tx('TENTAR_DE_NOVO')"
        icon="i-ph-phone-bold"
        :color="semResposta ? 'slate' : 'blue'"
        :variant="semResposta ? 'faded' : 'solid'"
        lg
        :class="BOTAO"
        @click="emit('acao', 'ligarDeNovo')"
      />
    </template>

    <!-- Caixa oficial com o Híbrido (#3748): o cliente escreveu por esta conversa, então a mensagem chega a ele. Falar
         com ele vem primeiro (Mandar mensagem, ou Escolher modelo com a janela de 24 horas fechada); a ficha, depois. -->
    <template v-else-if="e === ESTADOS.SEM_WHATSAPP && mensagemChega(saida)">
      <NextButton
        :label="
          saida.mensagemSai
            ? tx('SAIDA.MANDAR_MENSAGEM')
            : tx('SAIDA.ESCOLHER_MODELO')
        "
        :icon="
          saida.mensagemSai
            ? 'i-ph-chat-circle-text-bold'
            : 'i-ph-chat-text-bold'
        "
        blue
        lg
        :class="BOTAO"
        @click="emit('acao', saida.mensagemSai ? 'escrever' : 'escolherModelo')"
      />
      <NextButton
        :label="tx('SAIDA.CONFERIR_O_NUMERO')"
        icon="i-ph-address-book-bold"
        slate
        faded
        lg
        :class="BOTAO"
        @click="emit('acao', 'anotarNoContato')"
      />
    </template>

    <NextButton
      v-else-if="e === ESTADOS.SEM_WHATSAPP"
      :label="tx('SAIDA.CONFERIR_O_NUMERO')"
      icon="i-ph-address-book-bold"
      blue
      lg
      :class="BOTAO"
      @click="emit('acao', 'anotarNoContato')"
    />

    <!-- Caixa oficial com o Híbrido desconectado (#3748), janela de 24 horas aberta: só a ligação parou, a mensagem sai
         pela oficial. Quem reconecta tem Reconectar primeiro; quem não reconecta, Mandar mensagem. Janela fechada: como
         a caixa WAHA desconectada, abaixo. -->
    <template v-else-if="e === ESTADOS.CAIXA_DESCONECTADA && saida.mensagemSai">
      <NextButton
        v-if="saida.podeReconectar"
        :label="tx('SAIDA.RECONECTAR_CAIXA')"
        icon="i-ph-qr-code-bold"
        blue
        lg
        :class="BOTAO"
        @click="emit('acao', 'reconectarCaixa')"
      />
      <NextButton
        :label="tx('SAIDA.MANDAR_MENSAGEM')"
        icon="i-ph-chat-circle-text-bold"
        :color="saida.podeReconectar ? 'slate' : 'blue'"
        :variant="saida.podeReconectar ? 'faded' : 'solid'"
        lg
        :class="BOTAO"
        @click="emit('acao', 'escrever')"
      />
    </template>

    <!-- Híbrido desconectado com a janela de 24 horas fechada (#3748): o modelo ainda sai pela oficial. Quem reconecta
         tem Reconectar primeiro e Escolher modelo; quem não reconecta, Escolher modelo e Tentar de novo. -->
    <template v-else-if="e === ESTADOS.CAIXA_DESCONECTADA && soModelo(saida)">
      <NextButton
        v-if="saida.podeReconectar"
        :label="tx('SAIDA.RECONECTAR_CAIXA')"
        icon="i-ph-qr-code-bold"
        blue
        lg
        :class="BOTAO"
        @click="emit('acao', 'reconectarCaixa')"
      />
      <NextButton
        :label="tx('SAIDA.ESCOLHER_MODELO')"
        icon="i-ph-chat-text-bold"
        :color="saida.podeReconectar ? 'slate' : 'blue'"
        :variant="saida.podeReconectar ? 'faded' : 'solid'"
        lg
        :class="BOTAO"
        @click="emit('acao', 'escolherModelo')"
      />
      <NextButton
        v-if="!saida.podeReconectar"
        :label="tx('TENTAR_DE_NOVO')"
        icon="i-ph-phone-bold"
        slate
        faded
        lg
        :class="BOTAO"
        @click="emit('acao', 'ligarDeNovo')"
      />
    </template>

    <!-- Sem "Mandar mensagem": com a caixa desconectada, a mensagem também não sairia. Quem não reconecta pede a quem
         o aviso diz e, quando a caixa voltar, liga de novo daqui. -->
    <NextButton
      v-else-if="e === ESTADOS.CAIXA_DESCONECTADA && saida.podeReconectar"
      :label="tx('SAIDA.RECONECTAR_CAIXA')"
      icon="i-ph-qr-code-bold"
      blue
      lg
      :class="BOTAO"
      @click="emit('acao', 'reconectarCaixa')"
    />

    <!-- Já em ligação em outra aba ou aparelho: a em curso abre aqui; a que ainda chama, espera e tenta de novo -->
    <NextButton
      v-else-if="e === ESTADOS.JA_EM_LIGACAO && outraEmCurso(saida.outra)"
      :label="t('LIGACAO_NO_PAINEL.JA_EM_LIGACAO.IR_PARA_LIGACAO')"
      icon="i-ph-phone-call-bold"
      blue
      lg
      :class="BOTAO"
      @click="emit('acao', 'abrirAOutra')"
    />

    <NextButton
      v-else-if="
        [ESTADOS.CAIXA_DESCONECTADA, ESTADOS.JA_EM_LIGACAO].includes(e)
      "
      :label="tx('TENTAR_DE_NOVO')"
      icon="i-ph-phone-bold"
      blue
      lg
      :class="BOTAO"
      @click="emit('acao', 'ligarDeNovo')"
    />

    <NextButton
      v-else-if="e === ESTADOS.LIMITE"
      :label="tx('SAIDA.MANDAR_MENSAGEM')"
      icon="i-ph-chat-circle-text-bold"
      blue
      lg
      :class="BOTAO"
      @click="emit('acao', 'escrever')"
    />

    <!-- Erro do sistema que se repetiu: um caminho até quem resolve, sem caçar o menu -->
    <NextButton
      v-if="e === ESTADOS.NAO_LIGOU"
      :label="tx('SAIDA.PEDIR_AJUDA')"
      icon="i-ph-lifebuoy-bold"
      slate
      ghost
      class="!h-11 self-center"
      @click="emit('acao', 'pedirAjuda')"
    />

    <NextButton
      v-if="!cancela"
      :label="tx('FECHAR')"
      slate
      ghost
      class="!h-11 self-center"
      @click="emit('acao', 'fechar')"
    />
  </div>
</template>
