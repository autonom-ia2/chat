<script setup>
// #3651 PR 2 — Conectar o WhatsApp oficial pelo Facebook: um botão principal, o que vai acontecer e o aviso do que muda
// no celular (a regra da Meta para número que já está no WhatsApp). A lógica da janela do Facebook é a de sempre
// (`useWhatsappEmbeddedSignup`); esta tela só troca a casca. Cada caminho que não conecta fica na tela, com a saída: a
// janela fechou (ou o navegador bloqueou), o Facebook não confirmou (confere a lista por um minuto e segue sozinha), o
// Facebook devolveu um erro, a conexão não terminou do nosso lado, o número já está em um canal e a Meta fora do ar.
// "Conectar de outro jeito" leva aos dados da Meta e à Twilio, para quem já tem conta lá.
import {
  computed,
  nextTick,
  onBeforeUnmount,
  onMounted,
  ref,
  watch,
} from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import {
  useWhatsappEmbeddedSignup,
  SIGNUP_TIMEOUT_CODE,
} from 'dashboard/composables/useWhatsappEmbeddedSignup';
import { setupFacebookSdk } from '../../channels/whatsapp/utils';
import { parseAPIErrorResponse } from 'dashboard/store/utils/api';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import {
  soDigitosDoTelefone,
  telefoneLegivel,
} from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';
import MolduraDaJornada from './MolduraDaJornada.vue';
import AvisoDaJornada from './AvisoDaJornada.vue';
import BotaoDaJornada from './BotaoDaJornada.vue';
import PedirAjudaAEquipe from './PedirAjudaAEquipe.vue';
import { ROTAS, rotaDoPasso } from './jornada';

const props = defineProps({
  // A Meta suspendeu a criação de canais pelo Facebook (o sistema sabe quando): o botão não aparece.
  foraDoAr: { type: Boolean, default: false },
});

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const store = useStore();
const { runEmbeddedSignup, cancelEmbeddedSignup } = useWhatsappEmbeddedSignup();
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const tk = (chave, valores) =>
  t(`CANAIS_DE_ATENDIMENTO.CONECTAR.OFICIAL.${chave}`, valores);

// 'inicio' | 'janela' | 'conectando' | 'conferindo' | 'nao-confirmou' | 'fechou' | 'falhou' | 'nao-terminou' |
// 'repetido' | 'sem-facebook' (a janela do Facebook não carregou nesta página)
const estado = ref('inicio');
const respostaDoFacebook = ref('');
const numeroRepetido = ref('');
const outroJeitoAberto = ref(false);
const verResposta = ref(false);

const caixas = useMapGetter('inboxes/getInboxes');
const idsDoOficial = () =>
  caixas.value
    .filter(caixa => caixa.channel_type === INBOX_TYPES.WHATSAPP)
    .map(caixa => caixa.id);

const outroJeito = provider => ({
  name: 'settings_inboxes_page_channel',
  params: { accountId: route.params.accountId, sub_page: 'whatsapp' },
  query: { provider },
});
const doCelular = computed(() => ({
  name: 'settings_inboxes_page_channel',
  params: { accountId: route.params.accountId, sub_page: 'whatsapp_api' },
}));
const listaDeCanais = computed(() => ({
  name: 'settings_inbox_list',
  params: { accountId: route.params.accountId },
}));
// O número que já está num canal: se o canal é desta conta, o botão leva direto a ele.
const canalDoNumero = computed(() => {
  const digitos = soDigitosDoTelefone(numeroRepetido.value);
  if (!digitos) return null;
  return (
    caixas.value.find(
      caixa => soDigitosDoTelefone(caixa.phone_number || '') === digitos
    ) || null
  );
});

// Carregar o Facebook antes do toque: com ele já na página, o navegador abre a janela sem tratar como propaganda.
const prepararFacebook = async () => {
  try {
    await setupFacebookSdk(
      window.chatwootConfig?.whatsappAppId,
      window.chatwootConfig?.whatsappApiVersion
    );
    if (estado.value === 'sem-facebook') estado.value = 'inicio';
  } catch {
    estado.value = 'sem-facebook';
  }
};
// A lista de canais em dia antes do toque: é contra ela que a conferência acha o canal novo. Buscar depois do toque
// atrasaria a janela, e o navegador a trataria como propaganda. Sem ela em dia, a conferência não adivinha.
const listaEmDia = ref(false);
onMounted(async () => {
  if (props.foraDoAr) return;
  prepararFacebook();
  listaEmDia.value = !!(await store.dispatch('inboxes/get'));
});

const seguir = id =>
  router.replace(rotaDoPasso({ ...route, query: {} }, ROTAS.QUEM, Number(id)));

// O Facebook não confirmou: pode ter dado certo do lado de lá. Confere a lista de canais por até um minuto e segue
// sozinha se um WhatsApp oficial novo aparecer (`antes`: os que já existiam). Com o número do canal (`id`: criado, mas a
// lista não veio), espera só ele aparecer na lista inteira.
const UM_MINUTO = 60 * 1000;
const A_CADA = 5 * 1000;
let conferencia = null;
// Quem saiu da tela não é levado de volta por uma rodada que ainda estava esperando a lista.
let naTela = true;
const pararDeConferir = () => {
  clearTimeout(conferencia);
  conferencia = null;
};
const conferir = ({ antes = [], id = null }) => {
  estado.value = 'conferindo';
  const ate = Date.now() + UM_MINUTO;
  const rodada = async () => {
    // Sem a lista (a busca falhou), não procura: o que está guardado pode ser só o resumo do canal criado.
    const veio = await store.dispatch('inboxes/get');
    if (!naTela) return;
    if (veio) listaEmDia.value = true;
    const oficiais = veio ? idsDoOficial() : [];
    const novo = id
      ? oficiais.find(cada => cada === id)
      : oficiais.find(cada => !antes.includes(cada));
    if (novo) {
      pararDeConferir();
      seguir(novo);
      return;
    }
    if (Date.now() >= ate) {
      pararDeConferir();
      estado.value = 'nao-confirmou';
      return;
    }
    conferencia = setTimeout(rodada, A_CADA);
  };
  rodada();
};
// A janela do Facebook pode ficar atrás da tela (ou, no celular, em outra aba). Depois de um tempo, a tela oferece abrir
// de novo: encerra a tentativa que ficou perdida e começa outra.
const NAO_VE_A_JANELA = 20 * 1000;
const naoVeAJanela = ref(false);
let esperaDaJanela = null;
let reabrindo = false;
watch(estado, agora => {
  clearTimeout(esperaDaJanela);
  naoVeAJanela.value = false;
  if (agora === 'janela')
    esperaDaJanela = setTimeout(() => {
      naoVeAJanela.value = true;
    }, NAO_VE_A_JANELA);
});
const abrirAJanelaDeNovo = () => {
  reabrindo = true;
  cancelEmbeddedSignup();
};

// Quem usa o teclado não perde o lugar: quando a tela muda de estado, o foco vai para a primeira ação do aviso novo.
const quadro = ref(null);
watch(estado, async () => {
  await nextTick();
  quadro.value?.querySelector('[data-aviso] :is(a[href], button)')?.focus();
});

onBeforeUnmount(() => {
  naTela = false;
  pararDeConferir();
  clearTimeout(esperaDaJanela);
});

const conectar = async () => {
  if (['janela', 'conectando', 'conferindo'].includes(estado.value)) return;
  respostaDoFacebook.value = '';
  verResposta.value = false;
  estado.value = 'janela';
  // Sem a lista em dia, um canal que já existia pareceria novo: aí a conferência não acontece.
  const antes = listaEmDia.value ? idsDoOficial() : null;

  let credenciais;
  try {
    credenciais = await runEmbeddedSignup();
  } catch (erro) {
    reabrindo = false;
    if (erro?.code === SIGNUP_TIMEOUT_CODE) {
      if (antes) conferir({ antes });
      else estado.value = 'nao-confirmou';
      return;
    }
    respostaDoFacebook.value = erro?.message || '';
    estado.value = 'falhou';
    return;
  }
  // A pessoa fechou a janela, ou o navegador não deixou abrir. Quem pediu para abrir de novo ganha outra janela.
  const deNovo = reabrindo;
  reabrindo = false;
  if (!credenciais) {
    estado.value = deNovo ? 'inicio' : 'fechou';
    if (deNovo) conectar();
    return;
  }

  estado.value = 'conectando';
  try {
    const criada = await store.dispatch(
      'inboxes/createWhatsAppEmbeddedSignup',
      credenciais
    );
    // A resposta traz só o número do canal: Quem atende precisa dele inteiro, então segue com a lista em dia. Se ela
    // não vier, a conferência busca de novo até achar o canal.
    const veio = criada?.id && (await store.dispatch('inboxes/get'));
    if (!naTela) return;
    if (veio) seguir(criada.id);
    else if (criada?.id) conferir({ id: criada.id });
    else if (antes) conferir({ antes });
    else estado.value = 'nao-confirmou';
  } catch (erro) {
    const dados = erro?.response?.data;
    if (dados?.code === 'phone_number_taken') {
      numeroRepetido.value = dados.phone_number || '';
      estado.value = 'repetido';
      return;
    }
    respostaDoFacebook.value =
      (erro?.response ? parseAPIErrorResponse(erro) : erro?.message) || '';
    estado.value = 'nao-terminou';
  }
};

// O que fica no topo de cada estado: título da tela e a frase de apoio.
const TOPO = {
  janela: 'JANELA',
  conectando: 'CONECTANDO',
  conferindo: 'CONFERINDO',
  'nao-confirmou': 'NAO_CONFIRMOU',
  fechou: 'FECHOU',
  falhou: 'FALHOU',
  'nao-terminou': 'NAO_TERMINOU',
  repetido: 'REPETIDO',
  'sem-facebook': 'SEM_FACEBOOK',
};
const grupo = computed(() =>
  props.foraDoAr ? 'FORA_DO_AR' : TOPO[estado.value] || 'INICIO'
);
const titulo = computed(() =>
  estado.value === 'janela' || estado.value === 'conectando'
    ? tk(`${grupo.value}.TITULO_DA_TELA`)
    : tk('TITULO')
);
const apoio = computed(() => tk(`${grupo.value}.APOIO`));
const esperando = computed(() =>
  ['janela', 'conectando', 'conferindo'].includes(estado.value)
);
const comBotaoDoFacebook = computed(
  () => !props.foraDoAr && estado.value === 'inicio'
);
</script>

<template>
  <MolduraDaJornada :passo="1" oficial :titulo="titulo" volta-para-a-escolha>
    <template #apoio>
      <p>{{ apoio }}</p>
    </template>

    <section
      ref="quadro"
      data-conectar-oficial
      :data-estado="foraDoAr ? 'fora-do-ar' : estado"
      class="flex flex-col gap-6 p-5 shadow-sm rounded-3xl bg-n-solid-1 ring-1 ring-inset ring-n-weak sm:p-8"
    >
      <!-- A Meta suspendeu a criação pelo Facebook: o botão não aparece, para não levar a um erro. -->
      <AvisoDaJornada
        v-if="foraDoAr"
        data-fora-do-ar
        :titulo="tk('FORA_DO_AR.AVISO_TITULO')"
        :texto="tk('FORA_DO_AR.AVISO_TEXTO')"
      >
        <template #acoes>
          <BotaoDaJornada
            data-usar-o-do-celular
            icone="i-lucide-smartphone"
            :para="doCelular"
            :rotulo="tk('FORA_DO_AR.USAR_O_DO_CELULAR')"
          />
          <PedirAjudaAEquipe motivo="FACEBOOK_FORA" oficial />
        </template>
      </AvisoDaJornada>

      <!-- Esperando a janela, a conexão ou a confirmação: a tela diz o que acontece, e quem fechou a janela é avisado. -->
      <AvisoDaJornada
        v-else-if="esperando"
        :data-esperando="estado"
        tom="azul"
        girando
        :titulo="tk(`${grupo}.AVISO_TITULO`)"
        :texto="tk(`${grupo}.AVISO_TEXTO`)"
      >
        <template v-if="estado === 'janela' && naoVeAJanela" #rodape>
          <div data-nao-ve-a-janela class="flex flex-col gap-3">
            <p class="m-0 text-base leading-relaxed text-n-slate-12">
              {{ tk('JANELA.NAO_VE') }}
            </p>
            <div class="flex flex-col sm:flex-row">
              <BotaoDaJornada
                data-abrir-de-novo
                secundario
                icone="i-ri-facebook-circle-fill"
                :rotulo="tk('FECHOU.BOTAO')"
                @click="abrirAJanelaDeNovo"
              />
            </div>
          </div>
        </template>
      </AvisoDaJornada>

      <AvisoDaJornada
        v-else-if="estado === 'sem-facebook'"
        data-sem-facebook
        alerta
        :titulo="tk('SEM_FACEBOOK.AVISO_TITULO')"
        :texto="tk('SEM_FACEBOOK.AVISO_TEXTO')"
      >
        <template #acoes>
          <BotaoDaJornada
            data-carregar-de-novo
            icone="i-lucide-refresh-cw"
            :rotulo="tk('SEM_FACEBOOK.BOTAO')"
            @click="prepararFacebook"
          />
          <PedirAjudaAEquipe motivo="FACEBOOK_NAO_CARREGOU" oficial />
        </template>
      </AvisoDaJornada>

      <AvisoDaJornada
        v-else-if="estado === 'fechou'"
        data-fechou
        alerta
        :titulo="tk('FECHOU.AVISO_TITULO')"
        :texto="tk('FECHOU.AVISO_TEXTO')"
      >
        <template #acoes>
          <BotaoDaJornada
            data-abrir-de-novo
            icone="i-ri-facebook-circle-fill"
            :rotulo="tk('FECHOU.BOTAO')"
            @click="conectar"
          />
        </template>
        <template #rodape>
          <p class="m-0 text-base leading-relaxed text-n-slate-12">
            {{ tk('FECHOU.SEM_FACEBOOK') }}
          </p>
          <PedirAjudaAEquipe motivo="SEM_FACEBOOK" oficial discreto />
        </template>
      </AvisoDaJornada>

      <AvisoDaJornada
        v-else-if="estado === 'nao-confirmou'"
        data-nao-confirmou
        alerta
        :titulo="tk('NAO_CONFIRMOU.AVISO_TITULO')"
        :texto="tk('NAO_CONFIRMOU.AVISO_TEXTO')"
      >
        <template #acoes>
          <BotaoDaJornada
            data-tentar-de-novo
            icone="i-ri-facebook-circle-fill"
            :rotulo="tk('NAO_CONFIRMOU.BOTAO')"
            @click="conectar"
          />
          <BotaoDaJornada
            data-ver-canais
            secundario
            :para="listaDeCanais"
            :rotulo="tk('VER_CANAIS')"
          />
          <PedirAjudaAEquipe motivo="FACEBOOK_NAO_CONFIRMOU" oficial />
        </template>
      </AvisoDaJornada>

      <AvisoDaJornada
        v-else-if="estado === 'falhou' || estado === 'nao-terminou'"
        :data-falhou="estado"
        alerta
        :titulo="tk(`${grupo}.AVISO_TITULO`)"
        :texto="tk(`${grupo}.AVISO_TEXTO`)"
      >
        <template #acoes>
          <BotaoDaJornada
            data-tentar-de-novo
            icone="i-ri-facebook-circle-fill"
            :rotulo="tk('TENTAR_DE_NOVO')"
            @click="conectar"
          />
          <PedirAjudaAEquipe
            :motivo="
              estado === 'falhou' ? 'FACEBOOK_RECUSOU' : 'NAO_TERMINOU_AQUI'
            "
            oficial
          />
        </template>
        <template v-if="respostaDoFacebook" #rodape>
          <button
            type="button"
            data-ver-resposta
            :aria-expanded="verResposta"
            class="inline-flex items-center self-start gap-1.5 px-1 text-base font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            @click="verResposta = !verResposta"
          >
            {{ tk(`${grupo}.VER_RESPOSTA`) }}
            <span
              class="size-4"
              :class="
                verResposta ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'
              "
              aria-hidden="true"
            />
          </button>
          <p
            v-if="verResposta"
            data-resposta
            class="p-3 m-0 text-sm break-words rounded-xl bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-weak"
          >
            {{ respostaDoFacebook }}
          </p>
        </template>
      </AvisoDaJornada>

      <AvisoDaJornada
        v-else-if="estado === 'repetido'"
        data-repetido
        alerta
        :titulo="
          numeroRepetido
            ? tk('REPETIDO.AVISO_TITULO', {
                numero: telefoneLegivel(numeroRepetido),
              })
            : tk('REPETIDO.AVISO_TITULO_SEM_NUMERO')
        "
        :texto="tk('REPETIDO.AVISO_TEXTO')"
      >
        <template #acoes>
          <BotaoDaJornada
            v-if="canalDoNumero"
            data-abrir-o-canal
            :para="{
              name: 'settings_inbox_show',
              params: {
                accountId: route.params.accountId,
                inboxId: canalDoNumero.id,
              },
            }"
            :rotulo="tk('REPETIDO.ABRIR_O_CANAL', { nome: canalDoNumero.name })"
          />
          <BotaoDaJornada
            v-else
            data-ver-canais
            :para="listaDeCanais"
            :rotulo="tk('VER_CANAIS')"
          />
          <BotaoDaJornada
            data-escolher-outro
            secundario
            icone="i-ri-facebook-circle-fill"
            :rotulo="tk('REPETIDO.OUTRO_NUMERO')"
            @click="conectar"
          />
        </template>
        <template v-if="!canalDoNumero" #rodape>
          <p class="m-0 text-base leading-relaxed text-n-slate-12">
            {{ tk('REPETIDO.OUTRA_CONTA') }}
          </p>
          <PedirAjudaAEquipe
            motivo="NUMERO_EM_OUTRO_CANAL"
            oficial
            discreto
            :numero="numeroRepetido"
          />
        </template>
      </AvisoDaJornada>

      <template v-if="!foraDoAr && estado === 'inicio'">
        <div class="flex flex-col gap-1.5">
          <h2 class="m-0 text-2xl font-semibold tracking-tight text-n-slate-12">
            {{ tk('INICIO.ENTRE') }}
          </h2>
          <p class="m-0 text-base leading-relaxed text-n-slate-11">
            {{ tk('INICIO.QUEM') }}
          </p>
        </div>
        <ol data-o-que-acontece class="flex flex-col gap-3 p-0 m-0 list-none">
          <li
            v-for="passo in ['ABRE', 'ESCOLHE', 'VOLTA']"
            :key="passo"
            class="flex items-start gap-3"
          >
            <span
              class="i-lucide-circle-check size-5 shrink-0 mt-0.5 text-n-teal-10"
              aria-hidden="true"
            />
            <span class="text-base leading-relaxed text-n-slate-12">
              {{ tk(`INICIO.${passo}`) }}
            </span>
          </li>
        </ol>

        <div
          data-onde-esta-o-numero
          class="flex flex-col gap-3 p-4 rounded-2xl bg-n-alpha-1 ring-1 ring-inset ring-n-weak sm:p-5"
        >
          <p class="m-0 text-base font-semibold text-n-slate-12">
            {{ tk('ANTES.TITULO') }}
          </p>
          <p
            v-for="caso in ['BUSINESS', 'COMUM', 'NOVO']"
            :key="caso"
            :data-caso="caso"
            class="m-0 text-base leading-relaxed text-n-slate-12"
          >
            <strong class="font-semibold">
              {{ tk(`ANTES.${caso}.PERGUNTA`) }}
            </strong>
            {{ tk(`ANTES.${caso}.RESPOSTA`) }}
          </p>
          <router-link
            :to="doCelular"
            data-usar-o-do-celular
            class="inline-flex items-center self-start gap-1.5 px-1 text-base font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          >
            {{ tk('ANTES.USAR_O_DO_CELULAR') }}
          </router-link>
        </div>
      </template>

      <div v-if="comBotaoDoFacebook" class="flex flex-col sm:flex-row">
        <BotaoDaJornada
          data-continuar-com-o-facebook
          icone="i-ri-facebook-circle-fill"
          :rotulo="tk('INICIO.BOTAO')"
          @click="conectar"
        />
      </div>

      <!-- Para quem já tem conta na Meta ou na Twilio. Nasce fechado: na dúvida, o Facebook. -->
      <div
        v-if="!esperando"
        data-outro-jeito
        class="flex flex-col gap-3 pt-5 border-t border-n-weak"
      >
        <button
          type="button"
          data-abrir-outro-jeito
          :aria-expanded="outroJeitoAberto"
          aria-controls="conectar-oficial-outro-jeito"
          class="inline-flex items-center self-start gap-1.5 px-1 text-base font-semibold rounded-lg min-h-11 text-n-slate-12 hover:text-n-blue-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          @click="outroJeitoAberto = !outroJeitoAberto"
        >
          {{ tk('OUTRO_JEITO.BOTAO') }}
          <span
            class="size-5"
            :class="
              outroJeitoAberto ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'
            "
            aria-hidden="true"
          />
        </button>
        <div
          v-if="outroJeitoAberto"
          id="conectar-oficial-outro-jeito"
          class="flex flex-col gap-3"
        >
          <p class="m-0 text-base leading-relaxed text-n-slate-11">
            {{ tk('OUTRO_JEITO.APOIO') }}
          </p>
          <div class="grid grid-cols-1 gap-3 md:grid-cols-2">
            <router-link
              v-for="forma in [
                { chave: 'META', provider: 'whatsapp_manual' },
                { chave: 'TWILIO', provider: 'twilio' },
              ]"
              :key="forma.chave"
              :to="outroJeito(forma.provider)"
              :data-outra-forma="forma.provider"
              class="flex items-start h-full gap-3 p-4 transition rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-slate-6 hover:ring-n-slate-8 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
            >
              <span class="flex flex-col flex-1 min-w-0 gap-0.5">
                <span class="text-base font-semibold text-n-slate-12">
                  {{ tk(`OUTRO_JEITO.${forma.chave}.TITULO`) }}
                </span>
                <span class="text-sm leading-relaxed text-n-slate-11">
                  {{ tk(`OUTRO_JEITO.${forma.chave}.TEXTO`) }}
                </span>
              </span>
              <span
                class="i-lucide-arrow-right size-5 shrink-0 mt-0.5 text-n-slate-10 rtl:rotate-180"
                aria-hidden="true"
              />
            </router-link>
          </div>
        </div>
      </div>
    </section>
  </MolduraDaJornada>
</template>
