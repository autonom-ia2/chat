<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import { nomeOuTelefone } from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';
import BalaoDaConversa from '../com-guia/BalaoDaConversa.vue';
import AcaoDaCena from '../com-guia/conectar/AcaoDaCena.vue';
import LinkDaCena from '../com-guia/conectar/LinkDaCena.vue';
import TituloDaCena from '../com-guia/TituloDaCena.vue';

// Um cliente espera: o que ele disse, e um toque para responder.
const props = defineProps({
  // { nome, telefone, texto, anexo }
  conversa: { type: Object, required: true },
});
const emit = defineEmits(['responder', 'ver']);

const { t } = useI18n();
const RAIZ = 'ONBOARDING_TRAIL.COM_GUIA.COLEGA';
const texto = (chave, dados) => t(`${RAIZ}.ESPERANDO.${chave}`, dados || {});

// O nome comprido fica no título, onde quebra a linha.
const CABE_NO_BOTAO = 20;
const ANEXOS = { audio: 'AUDIO', image: 'FOTO', video: 'VIDEO' };

const cliente = computed(() => {
  const { nome, telefone } = props.conversa;
  const eNome = nome && (!telefone || nomeOuTelefone(nome, telefone) === nome);
  return eNome ? nome : '';
});
const mensagem = computed(() => {
  const { texto: escrito, anexo } = props.conversa;
  if (escrito) return escrito;
  return texto(anexo ? ANEXOS[anexo] || 'ARQUIVO' : 'MENSAGEM');
});
const botao = computed(() =>
  cliente.value && cliente.value.length <= CABE_NO_BOTAO
    ? texto('BOTAO', { cliente: cliente.value })
    : texto('BOTAO_SEM_NOME')
);
</script>

<template>
  <div>
    <TituloDaCena>
      {{ cliente ? texto('TITULO', { cliente }) : texto('TITULO_SEM_NOME') }}
    </TituloDaCena>
    <div class="mt-6 flex flex-col max-md:baixa:mt-4">
      <BalaoDaConversa :quem="cliente || texto('CLIENTE')" :texto="mensagem" />
    </div>
    <AcaoDaCena>
      <Button
        lg
        class="!rounded-xl font-semibold"
        icon="i-lucide-arrow-right"
        trailing-icon
        :label="botao"
        @click="emit('responder')"
      />
    </AcaoDaCena>
    <LinkDaCena class="mt-3" :rotulo="t(`${RAIZ}.VER`)" @click="emit('ver')" />
  </div>
</template>
