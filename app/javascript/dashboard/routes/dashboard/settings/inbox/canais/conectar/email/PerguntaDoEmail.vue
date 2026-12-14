<script setup>
// #3793 PR 5 — a primeira pergunta: qual e-mail os clientes usam. Antes de perguntar ao servidor, a tela confere o que
// dá para conferir aqui: o formato, o erro de digitação nos domínios mais comuns ("gmial.com") e o e-mail que já é um
// canal desta conta. O que a descoberta responde aparece logo embaixo, no mesmo quadro (o slot).
import { computed, ref, watch } from 'vue';
import { useRoute } from 'vue-router';
import { useMapGetter } from 'dashboard/composables/store';
import Input from 'dashboard/components-next/input/Input.vue';
import AvisoDaJornada from '../AvisoDaJornada.vue';
import BotaoDaJornada from '../BotaoDaJornada.vue';
import {
  caixaDoEmail,
  pareceEmail,
  sugestaoDeDigitacao,
} from './emailDaJornada';

const props = defineProps({
  email: { type: String, default: '' },
  buscando: { type: Boolean, default: false },
  // A descoberta já respondeu e o resultado está no slot: a frase de "funciona com" sai.
  comResultado: { type: Boolean, default: false },
});
const emit = defineEmits(['perguntar', 'mudou']);

const route = useRoute();
const caixas = useMapGetter('inboxes/getInboxes');

const digitado = ref(props.email);
watch(
  () => props.email,
  novo => {
    digitado.value = novo;
  }
);
const invalido = ref(false);
const sugestao = ref('');
// Quem diz "Não, está certo" não vê a sugestão de novo para o mesmo e-mail.
const recusada = ref('');
const jaAqui = ref(null);

const limpar = () => {
  invalido.value = false;
  sugestao.value = '';
  jaAqui.value = null;
};
const digitou = valor => {
  limpar();
  emit('mudou', String(valor || ''));
};

const perguntar = endereco => {
  limpar();
  digitado.value = endereco;
  emit('perguntar', endereco);
};
const continuar = () => {
  const texto = String(digitado.value || '').trim();
  limpar();
  if (!pareceEmail(texto)) {
    invalido.value = true;
    return;
  }
  const caixa = caixaDoEmail(caixas.value, texto);
  if (caixa) {
    jaAqui.value = caixa;
    return;
  }
  const certo = sugestaoDeDigitacao(texto);
  if (certo && recusada.value !== texto) {
    sugestao.value = certo;
    return;
  }
  perguntar(texto);
};
const estaCerto = () => {
  const texto = String(digitado.value || '').trim();
  recusada.value = texto;
  perguntar(texto);
};

const caminhoDaCaixa = computed(() => ({
  name: 'settings_inbox_show',
  params: { accountId: route.params.accountId, inboxId: jaAqui.value?.id },
}));
</script>

<template>
  <section
    data-pergunta-do-email
    class="flex flex-col gap-6 p-5 shadow-sm rounded-3xl bg-n-solid-1 ring-1 ring-inset ring-n-weak sm:p-8"
  >
    <div class="flex flex-col gap-1.5">
      <h2
        class="m-0 text-2xl font-semibold tracking-tight text-n-slate-12 text-balance"
      >
        {{ $t('CONECTAR_EMAIL.PERGUNTA.TITULO') }}
      </h2>
      <p class="m-0 text-base leading-relaxed text-n-slate-11">
        {{ $t('CONECTAR_EMAIL.PERGUNTA.APOIO') }}
      </p>
    </div>

    <form
      novalidate
      class="flex flex-col gap-3 sm:flex-row sm:items-start"
      @submit.prevent="continuar"
    >
      <Input
        v-model="digitado"
        data-campo="email"
        type="email"
        class="flex-1"
        custom-input-class="!h-12 !text-base"
        wrap-message
        :label="$t('CONECTAR_EMAIL.PERGUNTA.CAMPO')"
        :placeholder="$t('CONECTAR_EMAIL.PERGUNTA.EXEMPLO')"
        :message="invalido ? $t('CONECTAR_EMAIL.PERGUNTA.INVALIDO') : ''"
        :message-type="invalido ? 'error' : 'info'"
        @update:model-value="digitou"
      />
      <BotaoDaJornada
        data-continuar
        tipo="submit"
        :secundario="comResultado"
        :seta="!comResultado"
        class="sm:mt-7"
        :carregando="buscando"
        :rotulo="$t('CONECTAR_EMAIL.PERGUNTA.CONTINUAR')"
      />
    </form>

    <AvisoDaJornada
      v-if="sugestao"
      data-sugestao
      icone="i-lucide-spell-check"
      :titulo="$t('CONECTAR_EMAIL.SUGESTAO.TITULO', { email: sugestao })"
    >
      <template #acoes>
        <BotaoDaJornada
          data-usar-sugestao
          :rotulo="$t('CONECTAR_EMAIL.SUGESTAO.USAR', { email: sugestao })"
          @click="perguntar(sugestao)"
        />
        <BotaoDaJornada
          data-esta-certo
          secundario
          :rotulo="$t('CONECTAR_EMAIL.SUGESTAO.ESTA_CERTO')"
          @click="estaCerto"
        />
      </template>
    </AvisoDaJornada>

    <AvisoDaJornada
      v-else-if="jaAqui"
      data-ja-aqui
      tom="verde"
      :titulo="$t('CONECTAR_EMAIL.JA_AQUI.TITULO', { email: jaAqui.email })"
      :texto="$t('CONECTAR_EMAIL.JA_AQUI.TEXTO', { nome: jaAqui.name })"
    >
      <template #acoes>
        <BotaoDaJornada
          data-abrir-canal
          seta
          :para="caminhoDaCaixa"
          :rotulo="$t('CONECTAR_EMAIL.JA_AQUI.ABRIR')"
        />
      </template>
    </AvisoDaJornada>

    <AvisoDaJornada
      v-else-if="buscando"
      data-buscando
      tom="azul"
      girando
      :titulo="$t('CONECTAR_EMAIL.PERGUNTA.BUSCANDO')"
    />

    <slot />

    <p
      v-if="!buscando && !comResultado"
      class="flex items-start gap-2 m-0 text-sm leading-relaxed text-n-slate-11"
    >
      <span class="i-lucide-info size-4 shrink-0 mt-0.5" aria-hidden="true" />
      {{ $t('CONECTAR_EMAIL.PERGUNTA.FUNCIONA') }}
    </p>
  </section>
</template>
