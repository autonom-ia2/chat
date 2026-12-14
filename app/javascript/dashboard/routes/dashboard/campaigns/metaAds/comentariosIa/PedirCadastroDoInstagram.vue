<script setup>
// #3492: os comentários do Instagram ainda não foram liberados pela Meta para todos (a permissão de comentários está em
// teste: só vale para os Instagrams cadastrados como testadores do app). Reconectar não resolve; o que resolve é a nossa
// equipe cadastrar o Instagram no teste. "Pedir o cadastro" abre o e-mail da pessoa com o pedido pronto (conta, @, quem
// pede). O endereço é o do atendimento de cada instalação (WHATSAPP_CONNECTION_HELP_EMAIL, o mesmo do "Pedir ajuda" do
// WhatsApp). Sem ele, o botão abre a Central de Ajuda. Quem usa o e-mail no navegador e vê nada abrir tem o endereço
// escrito e o Copiar. Depois do cadastro feito, o login antigo não ganha a permissão sozinho: embaixo fica o "Conectar o
// Instagram" (`reconexao`, de useReconectar), como segundo passo.
import { computed, nextTick, onBeforeUnmount, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useMapGetter } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import Button from 'dashboard/components-next/button/Button.vue';

const props = defineProps({
  perfil: { type: String, default: '' },
  // Sem o @ (quem não participa da caixa), o e-mail leva o id da caixa: o suporte acha o Instagram por ele.
  caixaId: { type: Number, default: null },
  // { acao, botao, passo, erro, indo } de useReconectar. Sem ela, só o pedido do cadastro.
  reconexao: { type: Object, default: null },
  // No aviso do topo da tela, o triângulo dos outros avisos âmbar.
  icone: { type: Boolean, default: false },
  // Acabou de voltar do login com tudo certo, mas sem os comentários: diz que a entrada funcionou.
  entrou: { type: Boolean, default: false },
  // Na volta de um login que não deu, o primeiro passo é tentar de novo (cancelou, outro @): o cadastro vem embaixo,
  // para quem entra com o Instagram certo e mesmo assim não conecta.
  secundario: { type: Boolean, default: false },
});
const emit = defineEmits(['conectar']);

const KEY = 'META_ADS_COMMENTS_AI.SCREEN.CADASTRO';
const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const globalConfig = useMapGetter('globalConfig/get');
const currentUser = useMapGetter('getCurrentUser');
const getAccount = useMapGetter('accounts/getAccount');

const endereco = computed(
  () => globalConfig.value?.whatsappConnectionHelpEmail?.trim() || ''
);
const texto = computed(() => {
  if (!endereco.value) return t(`${KEY}.SEM_EMAIL`);
  return props.perfil
    ? t(`${KEY}.TEXTO`, { email: endereco.value, perfil: props.perfil })
    : t(`${KEY}.TEXTO_SEM_PERFIL`, { email: endereco.value });
});

const mailto = computed(() => {
  const { accountId } = route.params;
  const conta = getAccount.value?.(Number(accountId)) || {};
  const quem =
    currentUser.value?.available_name || currentUser.value?.name || '';
  const perfil = props.perfil
    ? `@${props.perfil}`
    : t(`${KEY}.EMAIL.CAIXA`, { id: props.caixaId || '' });
  const linhas = [
    t(`${KEY}.EMAIL.INTRO`),
    '',
    t(`${KEY}.EMAIL.CONTA`, { nome: conta.name || '', id: accountId }),
    t(`${KEY}.EMAIL.PERFIL`, { perfil }),
    t(`${KEY}.EMAIL.QUEM`, { nome: quem }),
  ];
  const assunto = t(`${KEY}.EMAIL.ASSUNTO`, { perfil, conta: accountId });
  return `mailto:${endereco.value}?subject=${encodeURIComponent(assunto)}&body=${encodeURIComponent(linhas.join('\r\n'))}`;
});

const raiz = ref(null);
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
  // O link não diz se o e-mail abriu: o foco vai para o Copiar, o próximo passo de quem não viu nada abrir.
  await nextTick();
  raiz.value?.querySelector('[data-ia-pedir-cadastro-copiar]')?.focus();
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
    useAlert(t(`${KEY}.NAO_COPIOU`));
  }
};
onBeforeUnmount(() => clearTimeout(voltaDoCopiado));
</script>

<template>
  <div
    ref="raiz"
    data-ia-pedir-cadastro
    class="flex flex-col items-start gap-3"
  >
    <p
      v-if="entrou"
      data-ia-pedir-cadastro-entrou
      class="m-0 flex items-start gap-2 text-sm font-medium leading-6 text-n-amber-12"
    >
      <span
        v-if="icone"
        class="i-lucide-triangle-alert mt-1 size-4 shrink-0"
        aria-hidden="true"
      />
      {{ t(`${KEY}.ENTROU_MAS`) }}
    </p>
    <p
      class="m-0 flex items-start gap-2 text-sm font-medium leading-6 text-n-amber-12"
      :class="{ 'pl-6': icone && entrou }"
    >
      <span
        v-if="icone && !entrou"
        class="i-lucide-triangle-alert mt-1 size-4 shrink-0"
        aria-hidden="true"
      />
      <span>
        <!-- O espaço vai dentro do texto: o compilador tira o que fica entre as tags. -->
        <template v-if="secundario">{{
          `${t(`${KEY}.SE_NAO_CONECTAR`)} `
        }}</template>
        <span data-ia-pedir-cadastro-texto>{{ texto }}</span>
      </span>
    </p>
    <div class="flex flex-wrap items-center gap-2">
      <Button
        type="button"
        data-ia-pedir-cadastro-botao
        :color="secundario ? 'slate' : 'blue'"
        :variant="secundario ? 'faded' : 'solid'"
        :icon="endereco ? 'i-lucide-mail' : 'i-lucide-life-buoy'"
        :label="endereco ? t(`${KEY}.BOTAO`) : t(`${KEY}.SUPORTE`)"
        class="!min-h-11 !rounded-xl"
        @click="pedir"
      />
      <Button
        v-if="endereco"
        type="button"
        data-ia-pedir-cadastro-copiar
        color="slate"
        variant="faded"
        :icon="copiado ? 'i-lucide-check' : 'i-lucide-copy'"
        :label="copiado ? t(`${KEY}.COPIADO`) : t(`${KEY}.COPIAR`)"
        class="!min-h-11 !rounded-xl"
        @click="copiar"
      />
    </div>
    <template v-if="reconexao">
      <p
        data-ia-pedir-cadastro-depois
        class="m-0 text-sm leading-6 text-n-slate-11"
      >
        {{ `${t(`${KEY}.JA_CADASTRADO`)} ${reconexao.passo}` }}
      </p>
      <Button
        v-if="reconexao.acao !== 'pedir'"
        type="button"
        data-ia-pedir-cadastro-conectar
        color="slate"
        variant="faded"
        icon="i-lucide-plug"
        :label="reconexao.botao"
        :is-loading="Boolean(reconexao.indo)"
        class="!min-h-11 !rounded-xl"
        @click="emit('conectar')"
      />
      <p
        v-if="reconexao.erro"
        data-ia-pedir-cadastro-erro
        class="m-0 text-sm leading-6 text-n-ruby-11"
      >
        {{ reconexao.erro }}
      </p>
    </template>
  </div>
</template>
