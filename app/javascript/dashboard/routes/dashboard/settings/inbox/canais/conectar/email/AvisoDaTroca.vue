<script setup>
// #3793 — trocar a chave do Google ou da Microsoft que já conectou e-mails desta conta: a renovação de cada um usa a chave
// da conta, então com a chave nova cada e-mail para de receber até alguém entrar de novo com ele, uma vez. O aviso diz
// quais são e só aparece quando há algum. No passo de salvar, ele some se o ID colado é o mesmo (só o segredo mudou).
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import AvisoDaJornada from '../AvisoDaJornada.vue';
import { useContextoDoEmail } from './contexto';
import { nomesNaFrase } from './emailDaJornada';

const props = defineProps({
  // O ID que a pessoa está colando, no passo de salvar. Vazio: o começo do guia, antes de colar.
  clientId: { type: String, default: '' },
});

const { t, locale } = useI18n();
const ctx = useContextoDoEmail();
const mesmaChave = computed(
  () => !!props.clientId && props.clientId.trim() === ctx.chave.value.clientId
);
const n = computed(() =>
  ctx.chave.value.configurada && !mesmaChave.value
    ? ctx.chave.value.caixas || 0
    : 0
);
const uma = computed(() => n.value === 1);
const nomes = computed(() =>
  nomesNaFrase(ctx.chave.value.nomes, n.value, locale.value, resto =>
    t('CONECTAR_EMAIL.CONFERIR.MAIS', { n: resto })
  )
);
</script>

<template>
  <AvisoDaJornada
    v-if="n > 0"
    data-aviso-da-troca
    icone="i-lucide-refresh-cw"
    :titulo="
      uma
        ? t('CONECTAR_EMAIL.CONFERIR.TROCA_UMA_TITULO')
        : t('CONECTAR_EMAIL.CONFERIR.TROCA_VARIAS_TITULO', { n })
    "
    :texto="
      uma
        ? t('CONECTAR_EMAIL.CONFERIR.TROCA_UMA_TEXTO', { nomes })
        : t('CONECTAR_EMAIL.CONFERIR.TROCA_VARIAS_TEXTO', { nomes })
    "
  />
</template>
