<script setup>
// #3793 PR 5 — "Entrar com o Google / a Microsoft", com o que pode dar errado logo ali embaixo: a tela de entrar não abriu
// (pedir ajuda), ou a conta ainda não tem a chave (o guia, ou, para quem não mexe nas integrações, a quem pedir).
import { computed, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import BotaoDaJornada from '../BotaoDaJornada.vue';
import AvisoDaJornada from '../AvisoDaJornada.vue';
import AjudaDoEmail from './AjudaDoEmail.vue';
import { useContextoDoEmail } from './contexto';

const props = defineProps({
  rotulo: { type: String, default: '' },
  extra: { type: Object, default: () => ({}) },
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

// A conta não tem a chave e a pessoa pode criá-la: o guia começa.
watch(ctx.problema, problema => {
  if (problema === 'sem_chave' && ctx.chave.value.estado !== 'sem_permissao')
    ctx.ir(microsoft.value ? 'm0' : 'g0');
});
</script>

<template>
  <div data-botao-de-entrar class="flex flex-col gap-3">
    <div class="flex flex-col sm:flex-row">
      <BotaoDaJornada
        data-entrar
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
          doProvedor: microsoft
            ? $t('CONECTAR_EMAIL.GUIA.SEM_PERMISSAO.DA_MICROSOFT')
            : $t('CONECTAR_EMAIL.GUIA.SEM_PERMISSAO.DO_GOOGLE'),
          quem: ctx.quemAdministra.value,
        })
      "
    >
      <template #acoes>
        <AjudaDoEmail motivo="CHAVE" :email="ctx.email.value" :passo="texto" />
      </template>
    </AvisoDaJornada>
  </div>
</template>
