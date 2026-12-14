<script setup>
// #3669 — a parte "No seu site" do chat do site, no desenho novo: colocar o chat no site (e mandar o código para quem cuida
// dele), como ele aparece, o que o cliente pode fazer e o que perguntar antes de conversar. Junta a aba "Formulário Chat
// Pré" e o que era do chat do site na aba "Configurações". Ao lado, a prévia de como o cliente vê; no celular, ela fica
// em cima, perto da cor. Quem só pode ver lê tudo, com os controles travados, e ainda copia e manda o código.
import {
  computed,
  nextTick,
  onBeforeUnmount,
  onMounted,
  provide,
  reactive,
  ref,
} from 'vue';
import { useI18n } from 'vue-i18n';
import { onBeforeRouteLeave, onBeforeRouteUpdate } from 'vue-router';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import BotaoDaJornada from '../canais/conectar/BotaoDaJornada.vue';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import { usePermissionGranted } from 'dashboard/composables/useCanManage';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import CartaoDoCodigo from './noSeuSite/CartaoDoCodigo.vue';
import CartaoDaAparencia from './noSeuSite/CartaoDaAparencia.vue';
import CartaoDosRecursos from './noSeuSite/CartaoDosRecursos.vue';
import CartaoDasPerguntas from './noSeuSite/CartaoDasPerguntas.vue';
import PreviaDoChat from './noSeuSite/PreviaDoChat.vue';
import BotaoDoChat from './noSeuSite/BotaoDoChat.vue';
import { vistoNoSite } from './noSeuSite/codigoDoSite';

const props = defineProps({
  inbox: { type: Object, required: true },
  // "Ana Souza ou Bruno Lima": a quem quem só vê pede a mudança (vem do Settings, o mesmo do aviso do cabeçalho).
  quemMuda: { type: String, default: '' },
});

const podeMudar = usePermissionGranted('inbox_manage');
const accountId = useMapGetter('getCurrentAccountId');
const isFeatureEnabledonAccount = useMapGetter(
  'accounts/isFeatureEnabledonAccount'
);
const isOnChatwootCloud = useMapGetter('globalConfig/isOnChatwootCloud');

// Mesma regra da tela de sempre: com o e-mail de entrada ligado na conta, a chave aparece; no Chatwoot Cloud sem ele,
// aparece travada com o motivo; nos outros casos, não aparece.
const continuidade = computed(() => {
  if (
    isFeatureEnabledonAccount.value(
      accountId.value,
      FEATURE_FLAGS.INBOUND_EMAILS
    )
  )
    return 'livre';
  return isOnChatwootCloud.value ? 'travada' : 'escondida';
});

// #3687 e #3753 (A): a pessoa abre o site para conferir e volta para a aba. Enquanto o chat não foi visto, ou o site
// está com o código antigo, a tela busca o canal de novo: a visita dela já conta, e a linha fica verde sozinha.
const store = useStore();
const aoVoltarParaAba = () => {
  if (document.visibilityState !== 'visible') return;
  const esperando =
    vistoNoSite(props.inbox).estado !== 'visto' ||
    props.inbox.site_bubble_in_code === true;
  if (esperando) store.dispatch('inboxes/getItem', props.inbox.id);
};
onMounted(() => document.addEventListener('visibilitychange', aoVoltarParaAba));
onBeforeUnmount(() =>
  document.removeEventListener('visibilitychange', aoVoltarParaAba)
);

// O botão do chat no site (#3753): o que a prévia desenha.
const botao = ref({});
// Algum cartão mostra "Não deu para salvar": o botão azul da tela passa a ser o "Tentar de novo" dele.
const errosDeSalvar = reactive(new Set());
provide('avisarErroDeSalvar', (quem, comErro) =>
  comErro ? errosDeSalvar.add(quem) : errosDeSalvar.delete(quem)
);
// "Não mudou no site?": o código vai de novo pelo WhatsApp, e o cartão do código, com o "abriu", vem para a vista.
const cartaoDoCodigo = ref(null);
const mandarCodigoDeNovo = async () => {
  cartaoDoCodigo.value?.mandarPeloWhatsapp();
  await nextTick();
  document
    .querySelector('[data-no-seu-site] [data-abriu]')
    ?.scrollIntoView({ block: 'center' });
};

// Sair da parte (outra parte, outra tela) com título, frase ou perguntas sem salvar: pergunta antes, para nada se perder.
const { t } = useI18n();
const cartaoDaAparencia = ref(null);
const botaoDoChat = ref(null);
const cartaoDasPerguntas = ref(null);
const avisoDeSair = ref(null);
const salvandoAoSair = ref(false);
let decidir = null;
const pendentes = () =>
  [cartaoDaAparencia.value, botaoDoChat.value, cartaoDasPerguntas.value].filter(
    cartao => cartao?.pendente
  );
const oQueMudou = computed(() => {
  const textos = cartaoDaAparencia.value?.pendente;
  const doBotao = botaoDoChat.value?.pendente;
  const lista = cartaoDasPerguntas.value?.pendente;
  if ((textos || doBotao) && lista)
    return t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.SAIR.OS_DOIS');
  if (textos) return t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.SAIR.TEXTOS');
  return doBotao
    ? t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.SAIR.TEXTO_DO_BOTAO')
    : t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.SAIR.PERGUNTAS');
});
const soTraducao = computed(
  () =>
    !cartaoDaAparencia.value?.pendente &&
    !botaoDoChat.value?.pendente &&
    cartaoDasPerguntas.value?.soTraducao
);
const tituloDoAviso = computed(() =>
  soTraducao.value
    ? t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.SAIR.TITULO_TRADUCAO')
    : t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.SAIR.TITULO', {
        oQue: oQueMudou.value,
      })
);
const apoioDoAviso = computed(() =>
  soTraducao.value
    ? t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.SAIR.APOIO_TRADUCAO')
    : t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.SAIR.APOIO')
);
const ESPERA_AO_SAIR = 3000;
const antesDeSair = async (para, de) => {
  if (para.fullPath === de.fullPath) return true;
  // O texto que acabou de sair do campo ainda está a caminho: espera um pouco. Salvou, sai; não salvou ou a rede está
  // lenta, o aviso abre, com "Salvar e sair" e "Sair sem salvar": ninguém fica preso esperando.
  await Promise.race([
    Promise.all([
      cartaoDaAparencia.value?.esperarSalvar(),
      botaoDoChat.value?.esperarSalvar(),
    ]),
    new Promise(resolve => {
      setTimeout(resolve, ESPERA_AO_SAIR);
    }),
  ]);
  // A resposta já está na loja; um tique e o cartão já compara com ela.
  await nextTick();
  if (!pendentes().length) return true;
  // Um aviso que ficou pendurado não segura nem autoriza este: ele fica.
  decidir?.(false);
  avisoDeSair.value?.open();
  return new Promise(resolve => {
    decidir = resolve;
  });
};
onBeforeRouteLeave(antesDeSair);
onBeforeRouteUpdate(antesDeSair);
const responder = sair => {
  const resolve = decidir;
  decidir = null;
  avisoDeSair.value?.close();
  resolve?.(sair);
};
const salvarESair = async () => {
  // O salvamento responde só ao aviso que o pediu: se a pessoa fechou e tentou sair de novo, não decide pelo novo aviso.
  const aviso = decidir;
  salvandoAoSair.value = true;
  const salvou = await Promise.all(
    pendentes().map(cartao => cartao.salvarPendente())
  );
  salvandoAoSair.value = false;
  const tudo = salvou.every(Boolean);
  if (decidir !== aviso) return;
  responder(tudo);
  if (tudo) return;
  // Não salvou: fica na tela, e o erro com o "Tentar de novo" vem para a vista, mesmo que o cartão esteja lá em cima.
  await nextTick();
  const erro = document.querySelector(
    '[data-no-seu-site] [data-erro-de-salvar]'
  );
  erro?.scrollIntoView({ block: 'center' });
  erro?.querySelector('[data-tentar-de-novo]')?.focus();
};
// Fechar a janela (Esc, tocar fora) é ficar.
const aoFecharOAviso = () => {
  if (decidir) responder(false);
};

const aparencia = ref({});
const perguntas = ref({});
const previa = computed(() => ({
  ...aparencia.value,
  perguntar: perguntas.value.perguntar,
  mensagem: perguntas.value.mensagem,
  perguntas: perguntas.value.perguntas || [],
  ...botao.value,
  logo: props.inbox.avatar_url,
  nome: props.inbox.name,
}));
</script>

<template>
  <div
    class="grid items-start gap-6 mx-6 max-w-6xl lg:grid-cols-[minmax(0,1fr)_20rem]"
    data-no-seu-site
  >
    <div class="flex flex-col min-w-0 gap-6">
      <CartaoDoCodigo
        ref="cartaoDoCodigo"
        :ha-erro-de-salvar="errosDeSalvar.size > 0"
        :inbox="inbox"
        :travada="!podeMudar"
      />
      <CartaoDaAparencia
        ref="cartaoDaAparencia"
        v-model:previa="aparencia"
        :inbox="inbox"
        :travada="!podeMudar"
      >
        <template #previa>
          <PreviaDoChat v-bind="previa" class="lg:hidden" />
        </template>
        <template #botao>
          <BotaoDoChat
            ref="botaoDoChat"
            v-model:previa="botao"
            :inbox="inbox"
            :travada="!podeMudar"
            @mandar-codigo="mandarCodigoDeNovo"
          />
        </template>
      </CartaoDaAparencia>
      <CartaoDosRecursos
        :inbox="inbox"
        :travada="!podeMudar"
        :continuidade="continuidade"
      />
      <CartaoDasPerguntas
        ref="cartaoDasPerguntas"
        v-model:previa="perguntas"
        :inbox="inbox"
        :quem-muda="quemMuda"
        :travada="!podeMudar"
      />
    </div>
    <aside class="sticky hidden top-6 lg:block" data-previa-ao-lado>
      <PreviaDoChat v-bind="previa" />
    </aside>
    <Dialog
      ref="avisoDeSair"
      type="alert"
      width="md"
      mobile-margin
      :title="tituloDoAviso"
      :description="apoioDoAviso"
      @close="aoFecharOAviso"
    >
      <template #footer>
        <div
          class="flex flex-col w-full gap-2 [&>*]:w-full [&>*]:justify-center"
        >
          <BotaoDaJornada
            :rotulo="$t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.SAIR.SALVAR')"
            :carregando="salvandoAoSair"
            data-salvar-e-sair
            @click="salvarESair"
          />
          <BotaoDaJornada
            secundario
            :rotulo="$t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.SAIR.DESCARTAR')"
            data-sair-sem-salvar
            @click="responder(true)"
          />
          <BotaoDaJornada
            secundario
            :rotulo="$t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.SAIR.FICAR')"
            data-continuar-aqui
            @click="responder(false)"
          />
        </div>
      </template>
    </Dialog>
  </div>
</template>
