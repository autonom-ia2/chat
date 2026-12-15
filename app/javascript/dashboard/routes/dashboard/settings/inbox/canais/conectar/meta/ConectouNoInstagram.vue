<script setup>
// #3911 — em Quem atende, o aviso verde "O @perfil conectou" e, para quem entrou com o perfil errado, "Não é este
// perfil?". A janela explica o que acontece: desfaz o canal que acabou de nascer e abre o Instagram de novo, com a dica
// de "Trocar de conta" (o login já pede a entrada de novo, mas o aplicativo pode entrar sozinho no último perfil).
// Só desfaz canal sem conversas, e só o administrador (o único que vê todas): com conversas, o link leva ao suporte em
// vez de apagar. O canal sai da lista num trabalho em segundo plano; a página só vai para o Instagram depois de o canal
// sumir, senão a volta com o mesmo perfil reaproveitaria o canal que está sendo apagado. Pedido aceito, a tela não pede
// para apagar de novo nem oferece "ficar com este": espera, diz que está demorando e, se passar de 3 min, explica que o
// canal ainda está saindo e leva à lista.
import { computed, onMounted, onUnmounted, ref } from 'vue';
import { useI18n, I18nT } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import InboxesAPI from 'dashboard/api/inboxes';
import ConversationAPI from 'dashboard/api/inbox/conversation';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import AvisoDaJornada from '../AvisoDaJornada.vue';
import BotaoDaJornada from '../BotaoDaJornada.vue';
import PedirAjudaAEquipe from '../PedirAjudaAEquipe.vue';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import { perfilDoInstagram } from './metaDaJornada';

const props = defineProps({
  caixa: { type: Object, required: true },
});

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const store = useStore();
// Quem sai da tela no meio da espera não é levado de volta ao Instagram depois.
let ativo = true;
onUnmounted(() => {
  ativo = false;
});
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const ti = (chave, valores) => t(`CONECTAR_META.INSTAGRAM.${chave}`, valores);
const AJUDA = 'CONECTAR_META.INSTAGRAM.AJUDA';

const perfil = computed(() => perfilDoInstagram(props.caixa));
// A contagem de conversas só vale para quem vê todas: o administrador. Quem apaga canais por uma função personalizada
// pode não ver as conversas deste canal, e a conta daria zero; para essa pessoa, o link não aparece.
const papel = useMapGetter('getCurrentRole');
const podeDesfazer = computed(() => papel.value === 'administrator');

// '' (ainda não sabe) | 'sem' | 'com': se o canal já recebeu conversas. Sem saber, o link não aparece.
const conversas = ref('');
const contarConversas = async () => {
  const { data } = await ConversationAPI.meta({
    inboxId: props.caixa.id,
    status: 'all',
  });
  return Number(data?.meta?.all_count || 0);
};
onMounted(async () => {
  if (!podeDesfazer.value) return;
  try {
    conversas.value = (await contarConversas()) ? 'com' : 'sem';
  } catch {
    conversas.value = '';
  }
});

const janela = ref(null);
// 'pergunta' | 'desfazendo' | 'nao-desfez' | 'ainda-apagando' | 'apagou' | 'tem-conversas'
const passo = ref('pergunta');
// O Dialog não diz se está aberto: a tela guarda, para não chamar showModal() em cima de uma janela aberta.
const aberta = ref(false);
const abrir = () => {
  // Pedido aceito e ainda saindo (ou já saiu): a janela volta a dizer isso, sem oferecer apagar de novo.
  if (!['ainda-apagando', 'apagou'].includes(passo.value))
    passo.value = conversas.value === 'com' ? 'tem-conversas' : 'pergunta';
  if (!aberta.value) janela.value?.open();
  aberta.value = true;
};
const fechar = () => janela.value?.close();
const A_CADA = 2000;
const DEMORANDO = 30 * 1000;
const ATE = 3 * 60 * 1000;
// Passados os 3 min, a tela continua conferindo, mais devagar, e avisa quando terminar.
const DEPOIS_A_CADA = 10 * 1000;
const DEPOIS_ATE = 15 * 60 * 1000;
const demorando = ref(false);
const esperar = ms =>
  new Promise(resolve => {
    setTimeout(resolve, ms);
  });
const sumiu = async (ate, intervalo) => {
  const comeco = Date.now();
  while (ativo && Date.now() - comeco < ate) {
    if (Date.now() - comeco >= DEMORANDO) demorando.value = true;
    // eslint-disable-next-line no-await-in-loop
    await esperar(intervalo);
    try {
      // eslint-disable-next-line no-await-in-loop
      const { data } = await InboxesAPI.get();
      const lista = data?.payload || [];
      if (!lista.some(cada => cada.id === props.caixa.id)) return true;
    } catch {
      // A lista não veio nesta rodada: tenta na próxima.
    }
  }
  return false;
};

// Primeiro sai da tela, depois atualiza a lista da loja: sem o canal na loja, esta tela viraria "canal não encontrado"
// antes de navegar. A lista nova chega no começo da jornada, que deixa de dizer "você já tem o @… conectado aqui".
const entrarDeNovo = async () => {
  await router.replace({
    name: 'settings_inboxes_page_channel',
    params: { accountId: route.params.accountId, sub_page: 'instagram' },
    query: { de_novo: '1' },
  });
  store.dispatch('inboxes/get');
};

const desfazer = async () => {
  if (passo.value === 'desfazendo') return;
  passo.value = 'desfazendo';
  try {
    // Conferido de novo na hora: uma conversa pode ter chegado depois que a tela abriu.
    if (await contarConversas()) {
      conversas.value = 'com';
      passo.value = 'tem-conversas';
      return;
    }
    await InboxesAPI.delete(props.caixa.id);
  } catch {
    passo.value = 'nao-desfez';
    return;
  }
  demorando.value = false;
  let saiu = await sumiu(ATE, A_CADA);
  if (!ativo) return;
  if (!saiu) {
    passo.value = 'ainda-apagando';
    saiu = await sumiu(DEPOIS_ATE, DEPOIS_A_CADA);
    // Nem assim: a janela fica com o pedido ao suporte.
    if (!ativo || !saiu) return;
  }
  if (passo.value === 'ainda-apagando') {
    // Terminou minutos depois: a pessoa pode ter fechado a janela. Ela volta com o passo seguinte, sem abrir o
    // Instagram sozinha.
    passo.value = 'apagou';
    abrir();
    return;
  }
  entrarDeNovo();
};
</script>

<template>
  <AvisoDaJornada
    data-conexao="conectou"
    tom="verde"
    :titulo="ti('QUEM.CONECTOU', { perfil })"
    :texto="ti('QUEM.CONECTOU_TEXTO')"
  >
    <button
      v-if="conversas"
      type="button"
      data-nao-e-este
      class="inline-flex items-center self-start gap-1.5 px-1 text-base font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
      @click="abrir"
    >
      {{ ti('QUEM.NAO_E') }}
    </button>
  </AvisoDaJornada>

  <Dialog
    ref="janela"
    type="edit"
    width="lg"
    mobile-margin
    :close-on-outside-click="!['desfazendo', 'apagou'].includes(passo)"
    :disable-close="['desfazendo', 'apagou'].includes(passo)"
    :title="
      passo === 'tem-conversas'
        ? ti('TROCA.TEM_CONVERSAS', { perfil })
        : ti('TROCA.TITULO')
    "
    :show-cancel-button="false"
    :show-confirm-button="false"
    @close="aberta = false"
  >
    <div data-trocar-perfil :data-passo="passo" class="flex flex-col gap-4">
      <template v-if="passo === 'tem-conversas'">
        <p class="m-0 text-base leading-relaxed text-n-slate-12">
          {{ ti('TROCA.TEM_CONVERSAS_TEXTO') }}
        </p>
        <div class="flex flex-col gap-2 sm:flex-row sm:flex-wrap">
          <PedirAjudaAEquipe
            :prefixo="AJUDA"
            motivo="PERFIL_ERRADO"
            :caixa="caixa"
            principal
          />
          <BotaoDaJornada
            data-fechar
            secundario
            :rotulo="ti('TROCA.FECHAR')"
            @click="fechar"
          />
        </div>
      </template>
      <AvisoDaJornada
        v-else-if="passo === 'ainda-apagando'"
        data-ainda-apagando
        tom="azul"
        icone="i-lucide-clock"
        :titulo="ti('TROCA.AINDA')"
        :texto="ti('TROCA.AINDA_TEXTO', { perfil })"
      >
        <template #acoes>
          <BotaoDaJornada
            data-fechar
            secundario
            :rotulo="ti('TROCA.FECHAR')"
            @click="fechar"
          />
          <PedirAjudaAEquipe
            :prefixo="AJUDA"
            motivo="NAO_DESFEZ"
            :caixa="caixa"
            discreto
          />
        </template>
      </AvisoDaJornada>
      <AvisoDaJornada
        v-else-if="passo === 'apagou'"
        data-apagou
        tom="verde"
        icone="i-lucide-check"
        :titulo="ti('TROCA.APAGOU', { perfil })"
        :texto="ti('TROCA.APAGOU_TEXTO')"
      >
        <template #acoes>
          <BotaoDaJornada
            data-entrar-de-novo
            icone="i-ri-instagram-line"
            :rotulo="ti('INICIO.BOTAO')"
            @click="entrarDeNovo"
          />
        </template>
      </AvisoDaJornada>
      <template v-else>
        <p
          v-if="passo !== 'nao-desfez'"
          class="m-0 text-base leading-relaxed text-n-slate-12"
        >
          {{ ti('TROCA.TEXTO', { perfil }) }}
        </p>
        <I18nT
          v-if="passo !== 'nao-desfez'"
          keypath="CONECTAR_META.INSTAGRAM.TROCA.DICA"
          tag="p"
          class="m-0 text-base leading-relaxed text-n-slate-12"
        >
          <template #perfil>{{ perfil }}</template>
          <template #trocar>
            <strong class="font-semibold">{{ ti('TROCA.TROCAR') }}</strong>
          </template>
        </I18nT>
        <AvisoDaJornada
          v-if="passo === 'nao-desfez'"
          data-nao-desfez
          alerta
          :titulo="ti('TROCA.NAO_DESFEZ')"
          :texto="ti('TROCA.NAO_DESFEZ_TEXTO', { perfil })"
        />
        <p
          v-if="passo === 'desfazendo' && demorando"
          data-demorando
          role="status"
          class="m-0 text-base text-n-slate-11"
        >
          {{ ti('TROCA.DEMORANDO') }}
        </p>
        <div class="flex flex-col gap-2 sm:flex-row sm:flex-wrap">
          <BotaoDaJornada
            data-desfazer
            icone="i-ri-instagram-line"
            :carregando="passo === 'desfazendo'"
            :rotulo="
              passo === 'desfazendo'
                ? ti('TROCA.DESFAZENDO')
                : passo === 'nao-desfez'
                  ? ti('TROCA.TENTAR')
                  : ti('TROCA.BOTAO')
            "
            @click="desfazer"
          />
          <PedirAjudaAEquipe
            v-if="passo === 'nao-desfez'"
            :prefixo="AJUDA"
            motivo="NAO_DESFEZ"
            :caixa="caixa"
            discreto
          />
          <!-- Sem o X na janela: "Ficar com este" é a saída também depois do erro. -->
          <BotaoDaJornada
            v-if="passo !== 'desfazendo'"
            data-ficar
            secundario
            :rotulo="ti('TROCA.FICAR')"
            @click="fechar"
          />
        </div>
      </template>
    </div>
  </Dialog>
</template>
