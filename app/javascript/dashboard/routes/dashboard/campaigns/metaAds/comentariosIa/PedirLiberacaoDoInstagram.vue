<script setup>
// #3492: o pedido à nossa equipe, por e-mail, com a mensagem pronta (conta, @ ou id da caixa, quem pede). Dois casos:
// - 'liberar': a leitura de comentários do Instagram ainda é liberada aos poucos pela Meta (a permissão está em teste: só
//   os Instagrams cadastrados como testadores do app têm). Entrar de novo não resolve; quem libera somos nós.
// - 'login': o botão "Entrar no Instagram" não abriu o login, e tentar de novo não resolve (recusa do servidor).
// O endereço é o do atendimento de cada instalação (WHATSAPP_CONNECTION_HELP_EMAIL, o mesmo do "Pedir ajuda" do WhatsApp,
// PedirAjudaPorEmail). Muita gente no computador não tem aplicativo de e-mail: o endereço fica escrito, com o Copiar, e
// depois do toque a caixa do endereço ganha destaque e o foco. Sem o endereço, ninguém recebe nada: a tela dá a frase
// pronta para copiar e mandar ao atendimento, e o botão vira "Ver a ajuda" (Central de Ajuda), sem prometer resposta.
import { computed, nextTick, onBeforeUnmount, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useMapGetter } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import Button from 'dashboard/components-next/button/Button.vue';

const props = defineProps({
  caso: { type: String, default: 'liberar' },
  perfil: { type: String, default: '' },
  // Sem o @ (quem não participa da caixa), o e-mail leva o id da caixa: a equipe acha o Instagram por ele.
  caixaId: { type: Number, default: null },
  // O botão é o passo principal do aviso (azul) ou divide a vez com outro (cinza).
  principal: { type: Boolean, default: false },
});

const KEY = 'META_ADS_COMMENTS_AI.SCREEN.PEDIDO';
const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const globalConfig = useMapGetter('globalConfig/get');
const currentUser = useMapGetter('getCurrentUser');
const getAccount = useMapGetter('accounts/getAccount');

const endereco = computed(
  () => globalConfig.value?.whatsappConnectionHelpEmail?.trim() || ''
);
const caso = computed(() => (props.caso === 'login' ? 'LOGIN' : 'LIBERAR'));

const perfilOuCaixa = computed(() =>
  props.perfil
    ? `@${props.perfil}`
    : t(`${KEY}.EMAIL.CAIXA`, { id: props.caixaId || '' })
);
const frase = computed(() =>
  t(`${KEY}.${caso.value}.FRASE`, {
    perfil: perfilOuCaixa.value,
    conta: route.params.accountId,
  })
);

const mailto = computed(() => {
  const { accountId } = route.params;
  const conta = getAccount.value?.(Number(accountId)) || {};
  const quem =
    currentUser.value?.available_name || currentUser.value?.name || '';
  const perfil = perfilOuCaixa.value;
  const linhas = [
    t(`${KEY}.${caso.value}.INTRO`),
    '',
    t(`${KEY}.EMAIL.CONTA`, { nome: conta.name || '', id: accountId }),
    t(`${KEY}.EMAIL.PERFIL`, { perfil }),
    t(`${KEY}.EMAIL.QUEM`, { nome: quem }),
  ];
  const assunto = t(`${KEY}.${caso.value}.ASSUNTO`, {
    perfil,
    conta: accountId,
  });
  return `mailto:${endereco.value}?subject=${encodeURIComponent(assunto)}&body=${encodeURIComponent(linhas.join('\r\n'))}`;
});

const raiz = ref(null);
const tocou = ref(false);
const pedir = async () => {
  if (!endereco.value) {
    router.push({
      name: 'central_de_ajuda',
      params: { accountId: route.params.accountId },
    });
    return;
  }
  // Em outra aba: quem usa o e-mail no navegador não perde esta tela.
  window.open(mailto.value, '_blank', 'noopener');
  tocou.value = true;
  await nextTick();
  raiz.value?.querySelector('[data-ia-pedido-copiar]')?.focus();
};

const copiado = ref(false);
let voltaDoCopiado = null;
const copiar = async () => {
  try {
    await copyTextToClipboard(endereco.value || frase.value);
    copiado.value = true;
    clearTimeout(voltaDoCopiado);
    voltaDoCopiado = setTimeout(() => {
      copiado.value = false;
    }, 3000);
  } catch {
    useAlert(t(`${KEY}.NAO_COPIOU`));
  }
};
onBeforeUnmount(() => clearTimeout(voltaDoCopiado));
</script>

<template>
  <div
    ref="raiz"
    data-ia-pedido
    :data-caso="caso"
    class="flex w-full flex-col items-start gap-3"
  >
    <div
      v-if="!endereco"
      data-ia-pedido-sem-email
      class="flex w-full max-w-md flex-col gap-2 rounded-xl bg-n-alpha-1 p-3"
    >
      <p class="m-0 text-sm leading-6 text-n-slate-12">
        {{ t(`${KEY}.SEM_EMAIL`) }}
      </p>
      <p
        data-ia-pedido-frase
        class="m-0 select-all text-sm font-medium leading-6 text-n-slate-12"
      >
        {{ frase }}
      </p>
      <Button
        type="button"
        size="sm"
        data-ia-pedido-copiar
        :color="principal ? 'blue' : 'slate'"
        :variant="principal ? 'solid' : 'faded'"
        :icon="copiado ? 'i-lucide-check' : 'i-lucide-copy'"
        :label="copiado ? t(`${KEY}.COPIADO`) : t(`${KEY}.COPIAR_FRASE`)"
        class="!min-h-11 w-full !rounded-xl sm:w-auto sm:self-start"
        @click="copiar"
      />
    </div>
    <Button
      type="button"
      data-ia-pedido-botao
      :color="principal && endereco ? 'blue' : 'slate'"
      :variant="principal && endereco ? 'solid' : 'faded'"
      :icon="endereco ? 'i-lucide-mail' : 'i-lucide-life-buoy'"
      :label="endereco ? t(`${KEY}.${caso}.BOTAO`) : t(`${KEY}.VER_AJUDA`)"
      class="!min-h-11 w-full !rounded-xl sm:w-auto"
      @click="pedir"
    />
    <div
      v-if="endereco"
      data-ia-pedido-endereco
      :data-tocou="tocou || undefined"
      class="flex w-full max-w-md flex-col gap-2 rounded-xl border bg-n-alpha-1 p-3"
      :class="tocou ? 'border-n-amber-7' : 'border-transparent'"
    >
      <p class="m-0 text-sm leading-6 text-n-slate-12" aria-live="polite">
        {{ tocou ? t(`${KEY}.DEPOIS_DO_TOQUE`) : t(`${KEY}.SE_NAO_ABRIR`) }}
      </p>
      <div class="flex flex-wrap items-center gap-2">
        <span
          data-ia-pedido-email
          class="select-all break-all text-sm font-medium text-n-slate-12"
        >
          {{ endereco }}
        </span>
        <Button
          type="button"
          size="sm"
          data-ia-pedido-copiar
          color="slate"
          variant="faded"
          :icon="copiado ? 'i-lucide-check' : 'i-lucide-copy'"
          :label="copiado ? t(`${KEY}.COPIADO`) : t(`${KEY}.COPIAR`)"
          class="!min-h-11 !rounded-xl"
          @click="copiar"
        />
      </div>
    </div>
  </div>
</template>
