<script setup>
// #3651 — Conectar, parte 2: o QR Code (ou o código para digitar) dentro da jornada, com saída em cada caminho que não
// conecta. A lógica é a mesma da aba Conexão (settingsPage/useConexaoPorQr): o QR Code se renova sozinho, a tela tenta de
// novo sozinha e sabe por que não conectou. Aqui muda o desenho, a palavra (canal) e o fim: quando o celular lê, a tela
// avança sozinha para "Quem atende"; quem não pode ler agora segue a jornada e lê depois.
import { computed, onBeforeUnmount, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useStore } from 'dashboard/composables/store';
import NumeroComBandeira from '../NumeroComBandeira.vue';
import { nomeEEndereco } from '../estadoDoCanal';
import MolduraDaJornada from './MolduraDaJornada.vue';
import { useConexaoPorQr } from '../../settingsPage/useConexaoPorQr';
import ConexaoPorQr from './ConexaoPorQr.vue';
import { telaDaConexao } from './telaDaConexao';
import { ROTAS, rotaDoPasso } from './jornada';

const props = defineProps({
  // O canal. Com o nome `inbox`, como a conexão espera.
  inbox: { type: Object, required: true },
});
// `apagar`: quem digitou o número errado apaga o canal vazio. Quem abre o diálogo é a rota (ConectarPeloQr), que continua
// na tela depois de o canal sair da lista.
const emit = defineEmits(['apagar']);

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const store = useStore();

// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const tk = (chave, valores) =>
  t(`CANAIS_DE_ATENDIMENTO.CONECTAR.QR.${chave}`, valores);

// #3669: o miolo (a conexão) mora no ConexaoPorQr; a moldura da jornada fica aqui e lê a mesma tela para o título.
const conexao = useConexaoPorQr(props);
const tela = computed(() => telaDaConexao(conexao));
const { otherNumber } = conexao;

// O título do topo diz o mesmo que o miolo: quem já conectou, foi bloqueado ou perdeu o canal não lê "Vamos conectar".
const TITULOS = {
  conectou: 'TITULO_CONECTOU',
  codigo: 'TITULO_CODIGO',
  preparando: 'TITULO_PREPARANDO',
  'outro-numero': 'TITULO_OUTRO_CONECTOU',
  bloqueado: 'TITULO_BLOQUEADO',
  'sem-acesso': 'TITULO_SEM_ACESSO',
};
// "Leia o QR Code" só com o QR Code na tela; nos outros estados o topo não manda ler o que não está lá.
const titulo = computed(() => {
  if (TITULOS[tela.value]) return tk(TITULOS[tela.value]);
  if (tela.value === 'qr')
    return otherNumber.value ? tk('TITULO_OUTRO_NUMERO') : tk('TITULO');
  return tk('TITULO_GERAL');
});

const canal = computed(() => nomeEEndereco(props.inbox));

const quemAtende = computed(() => rotaDoPasso(route, ROTAS.QUEM));

// O celular leu: a lista de canais fica em dia (o selo "Falta conectar" sai) e a jornada segue sozinha. Quem saiu da
// tela enquanto a lista chegava não é puxado de volta.
let naTela = true;
onBeforeUnmount(() => {
  naTela = false;
});
watch(
  tela,
  async agora => {
    if (agora !== 'conectou') return;
    const destino = quemAtende.value;
    await store.dispatch('inboxes/get');
    if (naTela) router.replace(destino);
  },
  { immediate: true }
);
</script>

<template>
  <MolduraDaJornada
    :passo="1"
    :titulo="titulo"
    :sem-trilho="tela === 'sem-acesso'"
  >
    <template v-if="tela !== 'sem-acesso'" #apoio>
      <p data-canal-da-jornada>
        {{
          $t('CANAIS_DE_ATENDIMENTO.CONECTAR.APOIO_CANAL', { nome: canal.nome })
        }}
        <!-- #3837: no celular o endereço desce inteiro para a linha de baixo, sem o "·" sobrando no começo dela. -->
        <template v-if="canal.endereco">
          <span
            aria-hidden="true"
            class="hidden me-1 sm:inline before:content-['·']"
          />
          <span class="block sm:inline">
            <NumeroComBandeira :texto="canal.endereco" />
          </span>
        </template>
      </p>
    </template>

    <ConexaoPorQr
      :inbox="inbox"
      :conexao="conexao"
      :seguir="quemAtende"
      @apagar="emit('apagar')"
    >
      <!-- As saídas de quem não vai ler agora: seguir a jornada, ou apagar o canal vazio se o número estava errado. -->
      <template #rodape>
        <p
          class="flex flex-wrap items-center m-0 text-base gap-x-2 text-n-slate-11"
        >
          <span class="font-semibold text-n-slate-12">
            {{
              tela === 'preso'
                ? tk('SEM_CELULAR.PERGUNTA_PRESO')
                : tk('SEM_CELULAR.PERGUNTA')
            }}
          </span>
          <router-link
            :to="quemAtende"
            data-ler-depois
            class="inline-flex items-center font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          >
            {{
              tela === 'preso' ? tk('ENQUANTO_ISSO') : tk('SEM_CELULAR.ACAO')
            }}
          </router-link>
        </p>
        <p
          class="flex flex-wrap items-center m-0 text-base gap-x-2 text-n-slate-11"
        >
          <span class="font-semibold text-n-slate-12">
            {{ tk('NUMERO_ERRADO.PERGUNTA') }}
          </span>
          <button
            type="button"
            data-numero-errado
            class="inline-flex items-center p-0 font-semibold underline rounded-lg text-start min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            @click="emit('apagar')"
          >
            {{ tk('NUMERO_ERRADO.ACAO') }}
          </button>
        </p>
      </template>
    </ConexaoPorQr>
  </MolduraDaJornada>
</template>
