<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useEventListener } from '@vueuse/core';
import Button from 'dashboard/components-next/button/Button.vue';
import { quemEscreveu } from './quemEscreveu';
import BalaoDaConversa from '../BalaoDaConversa.vue';
import EscrevendoNaConversa from '../EscrevendoNaConversa.vue';
import TituloDaCena from '../TituloDaCena.vue';
import AcaoDaCena from '../conectar/AcaoDaCena.vue';
import LinkDaCena from '../conectar/LinkDaCena.vue';
import PedirAoSuporte from '../conectar/PedirAoSuporte.vue';

// O "oi" chegou e o agente responde, na frente dela. A conversa comprida rola
// dentro do cartão, a partir de quem escreveu, e o botão fica à vista.
const props = defineProps({
  teste: { type: Object, required: true },
  agente: { type: String, required: true },
  // Quem fez o cliente, quando a tela sabe: ela ou o Guia.
  cliente: { type: String, default: '' },
  demorou: { type: Boolean, default: false },
  // Já tentou de novo, e não deu: ela tem para onde ir.
  insistiu: { type: Boolean, default: false },
  ocupado: { type: Boolean, default: false },
  canal: { type: Object, required: true },
});
const emit = defineEmits(['ligar', 'tentar', 'desfazer', 'verConversas']);

const { t } = useI18n();
const COM_GUIA = 'ONBOARDING_TRAIL.COM_GUIA';
const RAIZ = `${COM_GUIA}.RESPOSTA.CONVERSA`;
const texto = (chave, dados) => t(`${RAIZ}.${chave}`, dados || {});

const respondeu = computed(() => props.teste.situacao === 'respondeu');
const titulo = computed(() => {
  if (respondeu.value) return texto('FUNCIONOU');
  return props.demorou
    ? texto('AINDA_NAO', { agente: props.agente })
    : texto('CHEGOU');
});
const quem = computed(() => {
  const { nome, telefone } = props.teste;
  return props.cliente || quemEscreveu(nome, telefone) || texto('CLIENTE');
});
// Quem volta horas depois não precisa saber de um tempo que não impressiona.
const tempo = computed(() => {
  const n = props.teste.segundos;
  const dados = { n, agente: props.agente };
  return n < 60 ? t(`${RAIZ}.SEGUNDOS`, dados, n) : texto('RESPONDEU', dados);
});

// Há conversa abaixo do que se vê: o fim esfumado avisa.
const conversa = ref(null);
const temMais = ref(false);
const medir = () => {
  const { scrollHeight, scrollTop, clientHeight } = conversa.value;
  temMais.value = scrollHeight - scrollTop - clientHeight > 4;
};
onMounted(medir);
watch(() => [props.teste, props.demorou, props.insistiu], medir, {
  flush: 'post',
});
useEventListener(window, 'resize', medir);
</script>

<template>
  <div>
    <TituloDaCena>
      {{ titulo }}
    </TituloDaCena>
    <p v-if="respondeu" class="mb-0 mt-2 text-base text-n-slate-11">
      {{ tempo }}
    </p>
    <div
      class="relative max-md:baixa:mt-4 md:baixa:mt-4"
      :class="respondeu ? 'mt-6' : 'mt-6 md:mt-8'"
    >
      <div
        ref="conversa"
        class="flex flex-col gap-2 overflow-y-auto rounded-2xl outline-offset-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand md:max-h-[23rem] max-md:baixa:max-h-48 md:baixa:max-h-[11.25rem] md:gap-3 md:border md:border-n-weak md:bg-n-solid-1 md:p-6 md:shadow-sm dark:md:border-n-strong dark:md:bg-n-solid-2 md:baixa:py-3"
        role="log"
        tabindex="0"
        @scroll="medir"
      >
        <BalaoDaConversa
          v-for="(fala, indice) in teste.falas"
          :key="indice"
          :quem="fala.do_agente ? agente : quem"
          :texto="fala.texto || t(`${RAIZ}.SEM_TEXTO`)"
          :do-agente="fala.do_agente"
          :nome-a-vista="Boolean(teste.pelo_toque) && !fala.do_agente"
        />
        <EscrevendoNaConversa v-if="!respondeu && !demorou" />
      </div>
      <span
        v-if="temMais"
        class="pointer-events-none absolute inset-x-0 bottom-0 h-6 bg-gradient-to-t from-n-surface-1 to-transparent md:inset-x-px md:bottom-px md:rounded-b-2xl md:from-n-solid-1 dark:md:from-n-solid-2"
        aria-hidden="true"
      />
    </div>
    <AcaoDaCena v-if="respondeu || demorou">
      <Button
        v-if="respondeu"
        lg
        class="!rounded-xl font-semibold"
        icon="i-lucide-arrow-right"
        trailing-icon
        :label="texto('LIGAR', { agente })"
        :is-loading="ocupado"
        @click="emit('ligar')"
      />
      <Button
        v-else
        lg
        class="!rounded-xl font-semibold"
        icon="i-lucide-refresh-cw"
        :label="texto('DE_NOVO')"
        :is-loading="ocupado"
        @click="emit('tentar')"
      />
    </AcaoDaCena>
    <div
      class="mt-3 flex flex-wrap gap-x-4 empty:hidden max-md:baixa:mt-1 md:gap-x-6"
    >
      <!-- Tocou em ligar duas vezes: a conversa era esta. -->
      <LinkDaCena
        v-if="teste.pelo_toque && !(respondeu && insistiu)"
        :rotulo="texto('NAO_ERA')"
        @click="emit('desfazer')"
      />
      <template v-if="insistiu">
        <PedirAoSuporte
          :prefixo="`${COM_GUIA}.RESPOSTA.AJUDA`"
          :motivo="respondeu ? 'NAO_LIGOU' : 'NAO_RESPONDEU'"
          :caixa="canal"
          :rotulo="t(`${COM_GUIA}.CONECTAR.NOSSO_LADO.SUPORTE`)"
        />
        <LinkDaCena
          :rotulo="t(`${COM_GUIA}.CONECTAR.CONECTOU.BOTAO`)"
          @click="emit('verConversas')"
        />
      </template>
    </div>
  </div>
</template>
