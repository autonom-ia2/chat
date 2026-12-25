<script setup>
import { useI18n } from 'vue-i18n';
import { telefoneNoTexto } from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';
import { quemEscreveu } from './quemEscreveu';
import TituloDaCena from '../TituloDaCena.vue';
import LinkDaCena from '../conectar/LinkDaCena.vue';
import OpcaoDaCena from '../conectar/OpcaoDaCena.vue';

// Quem mandou o "oi" mudou o texto: ela reconhece pelo nome e pelo começo da
// mensagem.
defineProps({ outras: { type: Array, required: true } });
const emit = defineEmits(['escolher', 'nenhuma']);

const { t } = useI18n();
const texto = chave => t(`ONBOARDING_TRAIL.COM_GUIA.RESPOSTA.OUTRAS.${chave}`);
const quem = ({ nome, telefone }) => quemEscreveu(nome, telefone);
const comeco = outra => {
  const mensagem = outra.comeco || texto('SEM_TEXTO');
  // O título já é o número quando o contato não tem nome.
  return outra.telefone && quem(outra) === outra.nome
    ? `${telefoneNoTexto(outra.telefone)}: ${mensagem}`
    : mensagem;
};
</script>

<template>
  <div>
    <TituloDaCena>{{ texto('TITULO') }}</TituloDaCena>
    <div class="mt-6 grid gap-3 md:mt-8 md:gap-4 md:baixa:mt-4 md:baixa:gap-3">
      <OpcaoDaCena
        v-for="outra in outras"
        :key="outra.id"
        icone="i-lucide-message-circle"
        :titulo="quem(outra)"
        :texto="comeco(outra)"
        @click="emit('escolher', outra.id)"
      />
    </div>
    <LinkDaCena
      class="mt-3"
      :rotulo="texto('NENHUMA')"
      @click="emit('nenhuma')"
    />
  </div>
</template>
