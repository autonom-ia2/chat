<script setup>
// #3407 frente D: o número de WhatsApp está numa caixa de outra conta ou em outro sistema, e só a nossa equipe libera. "Pedir ajuda"
// abre o aplicativo de e-mail da pessoa com a mensagem pronta: conta, caixa, número, o caso e quem pede. Muita gente no computador
// não tem aplicativo de e-mail, e aí o link não abre nada: o endereço fica escrito, com o botão de copiar.
// O endereço é de cada instalação (WHATSAPP_CONNECTION_HELP_EMAIL, na configuração global). Sem ele, o botão abre a Central de Ajuda.
import { computed, nextTick, onBeforeUnmount, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter, useRoute } from 'vue-router';
import { useMapGetter } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import NextButton from 'dashboard/components-next/button/Button.vue';
import {
  soDigitosDoTelefone,
  telefoneLegivel,
} from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';

const props = defineProps({
  // `other_account`, `outside`, `ligacoes` ou `ligacoes_recusa` (#3617: ligações do WhatsApp oficial que só a equipe libera).
  caso: { type: String, required: true },
  numero: { type: String, default: '' },
  // A caixa da tela de conexão. Na criação ainda não há caixa.
  caixa: { type: Object, default: null },
  label: { type: String, required: true },
  // O botão é o passo principal da tela (azul) ou divide a vez com outro (contorno).
  principal: { type: Boolean, default: false },
  centrado: { type: Boolean, default: false },
});

const { t } = useI18n();
const router = useRouter();
const route = useRoute();
const globalConfig = useMapGetter('globalConfig/get');
const currentUser = useMapGetter('getCurrentUser');
const getAccount = useMapGetter('accounts/getAccount');

const endereco = computed(
  () => globalConfig.value?.whatsappConnectionHelpEmail?.trim() || ''
);
// No e-mail, o número inteiro e sem espaço, que a equipe acha na busca. Na tela, do jeito que se lê, sem quebrar no meio.
const digitos = computed(() => soDigitosDoTelefone(props.numero || ''));
const numeroDoEmail = computed(() =>
  digitos.value ? `+${digitos.value}` : ''
);
const numeroNaTela = computed(() =>
  digitos.value
    ? telefoneLegivel(`+${digitos.value}`)
        .replaceAll(' ', '\u00a0')
        .replaceAll('-', '\u2011')
    : ''
);

const mailto = computed(() => {
  const { accountId } = route.params;
  const conta = getAccount.value?.(Number(accountId)) || {};
  const quem =
    currentUser.value?.available_name || currentUser.value?.name || '';
  const ligacoes = props.caso.startsWith('ligacoes');
  const casos = {
    other_account: 'CASO_OUTRA_CONTA',
    outside: 'CASO_OUTRO_SISTEMA',
    ligacoes: 'CASO_LIGACOES',
    ligacoes_recusa: 'CASO_LIGACOES_RECUSA',
  };
  const linhas = [
    t(`INBOX_MGMT.AJUDA_POR_EMAIL.${ligacoes ? 'INTRO_LIGACOES' : 'INTRO'}`),
    '',
    t(`INBOX_MGMT.AJUDA_POR_EMAIL.${casos[props.caso]}`),
    t('INBOX_MGMT.AJUDA_POR_EMAIL.CONTA', {
      nome: conta.name || '',
      id: accountId,
    }),
    props.caixa
      ? t('INBOX_MGMT.AJUDA_POR_EMAIL.CAIXA', {
          nome: props.caixa.name,
          id: props.caixa.id,
        })
      : t('INBOX_MGMT.AJUDA_POR_EMAIL.SEM_CAIXA'),
    t('INBOX_MGMT.AJUDA_POR_EMAIL.NUMERO', { numero: numeroDoEmail.value }),
    t('INBOX_MGMT.AJUDA_POR_EMAIL.QUEM', { nome: quem }),
  ];
  const assunto = t(
    `INBOX_MGMT.AJUDA_POR_EMAIL.${ligacoes ? 'ASSUNTO_LIGACOES' : 'ASSUNTO'}`,
    {
      numero: numeroDoEmail.value,
      conta: accountId,
    }
  );
  // O "+" do número e as quebras de linha só chegam inteiros codificados.
  return `mailto:${endereco.value}?subject=${encodeURIComponent(assunto)}&body=${encodeURIComponent(linhas.join('\r\n'))}`;
});

// Com o endereço, o botão diz que vai abrir o e-mail.
const rotulo = computed(() =>
  endereco.value ? t('INBOX_MGMT.AJUDA_POR_EMAIL.BOTAO') : props.label
);

// O link não diz se o e-mail abriu. Depois do toque, a caixa do endereço ganha destaque e o foco vai para o Copiar: quem não viu
// nada abrir tem o próximo passo à mão.
const raiz = ref(null);
const tocou = ref(false);
const pedirAjuda = async () => {
  if (!endereco.value) {
    router.push({
      name: 'central_de_ajuda',
      params: { accountId: route.params.accountId },
    });
    return;
  }
  // Em outra aba: quem usa o e-mail no navegador (o Gmail como padrão) não perde esta tela, que confere sozinha.
  window.open(mailto.value, '_blank', 'noopener');
  tocou.value = true;
  await nextTick();
  raiz.value?.querySelector('[data-copiar-endereco]')?.focus();
};

const copiado = ref(false);
let voltaDoCopiado = null;
const copiar = async () => {
  try {
    await copyTextToClipboard(endereco.value);
    copiado.value = true;
    clearTimeout(voltaDoCopiado);
    voltaDoCopiado = setTimeout(() => {
      copiado.value = false;
    }, 3000);
  } catch {
    useAlert(t('INBOX_MGMT.AJUDA_POR_EMAIL.NAO_COPIOU'));
  }
};
onBeforeUnmount(() => clearTimeout(voltaDoCopiado));
</script>

<template>
  <div
    ref="raiz"
    data-ajuda-por-email
    class="flex flex-col w-full gap-3"
    :class="centrado ? 'items-center' : 'items-start'"
  >
    <div
      class="flex w-full gap-2"
      :class="
        centrado
          ? 'flex-col sm:flex-row sm:justify-center'
          : 'flex-col sm:flex-row sm:flex-wrap'
      "
    >
      <slot />
      <NextButton
        type="button"
        class="min-h-11"
        :color="principal ? 'blue' : 'slate'"
        :variant="principal ? 'solid' : 'outline'"
        :icon="endereco ? 'i-lucide-mail' : 'i-lucide-life-buoy'"
        :label="rotulo"
        data-pedir-ajuda
        @click="pedirAjuda"
      />
    </div>
    <div
      v-if="endereco"
      data-endereco-da-equipe
      :data-tocou="tocou || undefined"
      class="flex flex-col w-full max-w-md gap-2 px-3 py-3 text-left border rounded-lg bg-n-alpha-1"
      :class="tocou ? 'border-n-amber-7' : 'border-transparent'"
    >
      <p class="mb-0 text-sm text-n-slate-12" aria-live="polite">
        {{
          tocou
            ? t('INBOX_MGMT.AJUDA_POR_EMAIL.DEPOIS_DO_TOQUE', {
                numero: numeroNaTela,
              })
            : t('INBOX_MGMT.AJUDA_POR_EMAIL.SE_NAO_ABRIR', {
                numero: numeroNaTela,
              })
        }}
      </p>
      <div class="flex flex-wrap items-center gap-2">
        <span
          class="text-sm font-medium break-all select-all text-n-slate-12"
          data-endereco
        >
          {{ endereco }}
        </span>
        <NextButton
          type="button"
          size="sm"
          class="min-h-11"
          color="slate"
          variant="faded"
          :icon="copiado ? 'i-lucide-check' : 'i-lucide-copy'"
          :label="
            copiado
              ? t('INBOX_MGMT.AJUDA_POR_EMAIL.COPIADO')
              : t('INBOX_MGMT.AJUDA_POR_EMAIL.COPIAR')
          "
          data-copiar-endereco
          @click="copiar"
        />
      </div>
    </div>
    <!-- O que vem depois do e-mail. Sem o endereço da equipe, ninguém recebe nada: a tela não promete resposta. -->
    <slot v-if="endereco" name="depois" />
  </div>
</template>
