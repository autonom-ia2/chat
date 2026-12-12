<script setup>
// #3793 PR 5 — "Entrar com o Google / a Microsoft", com o que pode dar errado logo ali embaixo: a tela de entrar não abriu
// (pedir ajuda), ou a conta ainda não tem a chave (o guia, ou, para quem não mexe nas integrações, a quem pedir).
import { computed, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import BotaoDaJornada from '../BotaoDaJornada.vue';
import AvisoDaJornada from '../AvisoDaJornada.vue';
import AjudaDoEmail from './AjudaDoEmail.vue';
import PedidoPronto from './PedidoPronto.vue';
import { useContextoDoEmail } from './contexto';

const props = defineProps({
  rotulo: { type: String, default: '' },
  extra: { type: Object, default: () => ({}) },
  // Quando o entrar não é o passo principal da tela: botão de contorno, ou só um link.
  secundario: { type: Boolean, default: false },
  link: { type: Boolean, default: false },
});

const { t } = useI18n();
const ctx = useContextoDoEmail();
const microsoft = computed(() => ctx.provedor.value === 'microsoft');
const texto = computed(
  () =>
    props.rotulo ||
    (microsoft.value
      ? t('CONECTAR_EMAIL.MICROSOFT.ENTRAR')
      : t('CONECTAR_EMAIL.GOOGLE.ENTRAR'))
);
const entrar = () =>
  ctx.entrar(ctx.provedor.value, ctx.email.value, props.extra);
const doProvedor = computed(() =>
  microsoft.value
    ? t('CONECTAR_EMAIL.GUIA.SEM_PERMISSAO.DA_MICROSOFT')
    : t('CONECTAR_EMAIL.GUIA.SEM_PERMISSAO.DO_GOOGLE')
);
// O pedido pronto para quem administra a conta criar a chave.
const pedido = computed(() =>
  t('CONECTAR_EMAIL.GUIA.SEM_PERMISSAO.PEDIDO', {
    marca: ctx.marca.value,
    doProvedor: doProvedor.value,
    email: ctx.email.value,
  })
);

// A conta não tem a chave e a pessoa pode criá-la: o guia começa.
watch(ctx.problema, problema => {
  if (problema === 'sem_chave' && ctx.chave.value.estado !== 'sem_permissao')
    ctx.ir(microsoft.value ? 'm0' : 'g0');
});
</script>

<template>
  <div data-botao-de-entrar class="flex flex-col gap-3">
    <div v-if="link">
      <button
        type="button"
        data-entrar
        :disabled="ctx.entrando.value"
        class="px-1 text-base font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        @click="entrar"
      >
        {{ texto }}
      </button>
    </div>
    <div v-else class="flex flex-col sm:flex-row">
      <BotaoDaJornada
        data-entrar
        :secundario="secundario || ctx.problema.value === 'sem_chave'"
        :icone="microsoft ? 'i-woot-outlook' : 'i-woot-gmail'"
        :carregando="ctx.entrando.value"
        :rotulo="texto"
        @click="entrar"
      />
    </div>
    <p
      v-if="ctx.entrando.value"
      role="status"
      class="m-0 text-base text-n-slate-11"
    >
      {{ $t('CONECTAR_EMAIL.ENTRANDO') }}
    </p>
    <AvisoDaJornada
      v-else-if="ctx.problema.value === 'falhou'"
      data-nao-abriu
      alerta
      :titulo="$t('CONECTAR_EMAIL.NAO_ABRIU.TITULO')"
      :texto="$t('CONECTAR_EMAIL.NAO_ABRIU.TEXTO')"
    >
      <template #acoes>
        <AjudaDoEmail motivo="LOGIN" :email="ctx.email.value" :passo="texto" />
      </template>
    </AvisoDaJornada>
    <AvisoDaJornada
      v-else-if="ctx.problema.value === 'sem_chave'"
      data-sem-permissao
      alerta
      :titulo="$t('CONECTAR_EMAIL.GUIA.SEM_PERMISSAO.TITULO')"
      :texto="
        $t('CONECTAR_EMAIL.GUIA.SEM_PERMISSAO.TEXTO', {
          doProvedor,
          quem: ctx.quemAdministra.value,
        })
      "
    >
      <PedidoPronto :texto="pedido" />
      <template #acoes>
        <AjudaDoEmail
          discreto
          motivo="CHAVE"
          :email="ctx.email.value"
          :passo="texto"
        />
      </template>
    </AvisoDaJornada>
  </div>
</template>
