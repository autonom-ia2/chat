<script setup>
import { computed, onBeforeUnmount, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import ActionButton from '../public_booking_v2/components/ActionButton.vue';
import { abrir, enderecoDoPdf, pedirLinkNovo } from './api';
import Cabecalho from './components/Cabecalho.vue';
import CartaoDoSeguro from './components/CartaoDoSeguro.vue';
import Pergunta from './components/Pergunta.vue';
import Recado from './components/Recado.vue';
import { linkDoWhatsapp } from './helpers/whatsapp';

// "Meus seguros" (#4145): o segurado toca no link que a corretora mandou e vê o que tem. O segredo do link fica depois
// do "#" do endereço: o navegador não o manda ao servidor, e ele não entra em log nem em prévia.
const props = defineProps({
  publico: { type: String, default: '' },
  marca: { type: Object, required: true },
  whatsapp: { type: String, default: '' },
});

const TELAS = {
  ABRINDO: 'abrindo',
  PERGUNTA: 'pergunta',
  PAUSA: 'pausa',
  SEGUROS: 'seguros',
  LINK_NOVO: 'link_novo',
  PEDIR: 'pedir',
  SEM_CONEXAO: 'sem_conexao',
  NAO_ABRIU: 'nao_abriu',
};
// Falha nossa ou do sinal: a página insiste sozinha antes de dizer qualquer coisa.
const ESPERAS = [800, 2000];
// A apólice que a corretora acabou de guardar ainda está sendo lida: a página busca de novo sozinha, por até dez minutos.
const RELER = { cada: 15000, vezes: 40 };

const { t } = useI18n();
const tm = (chave, valores) => t(`MEUS_SEGUROS.${chave}`, valores);

const tela = ref(TELAS.ABRINDO);
const pergunta = ref({});
const errou = ref(false);
const enviando = ref(false);
const dados = ref({ nome: '', seguros: [] });
const abrindoWhatsapp = ref(false);
const segredo = window.location.hash.slice(1);

const titulo = computed(() =>
  dados.value.nome
    ? tm('TITULO_COM_NOME', { nome: dados.value.nome })
    : tm('TITULO')
);
const varios = computed(() => dados.value.seguros.length > 1);
// No computador, dois lados que não esperam um pelo outro; no celular, uma lista só, na ordem do servidor.
const telaLarga = window.matchMedia('(min-width: 768px)');
const larga = ref(telaLarga.matches);
const mudarDeTamanho = ({ matches }) => {
  larga.value = matches;
};
const colunas = computed(() => {
  const { seguros } = dados.value;
  if (!larga.value || !varios.value) return [seguros];
  return [0, 1].map(lado => seguros.filter((_, i) => i % 2 === lado));
});
const falar = computed(() => linkDoWhatsapp(props.whatsapp, tm('FALAR_TEXTO')));
const pedirAjuda = computed(() =>
  linkDoWhatsapp(props.whatsapp, tm('AJUDA_TEXTO'))
);

const esperar = ms =>
  new Promise(resolve => {
    setTimeout(resolve, ms);
  });
const insistir = async (pedido, vez = 0) => {
  try {
    return await pedido();
  } catch (falha) {
    const passageira = falha.status === 0 || falha.status >= 500;
    if (!passageira || vez >= ESPERAS.length) throw falha;
    await esperar(ESPERAS[vez]);
    return insistir(pedido, vez + 1);
  }
};
let releitura = null;
const reler = (vez = 0) => {
  if (vez >= RELER.vezes || !dados.value.seguros.some(({ lendo }) => lendo))
    return;
  releitura = setTimeout(async () => {
    dados.value = await abrir(props.publico, segredo).catch(() => dados.value);
    reler(vez + 1);
  }, RELER.cada);
};
const tentar = async resposta => {
  enviando.value = true;
  try {
    dados.value = await insistir(() => abrir(props.publico, segredo, resposta));
    tela.value = TELAS.SEGUROS;
    reler();
  } catch (falha) {
    if (falha.status === 401) {
      // Quem trocou a pergunta e errou continua na que escolheu.
      if (!resposta) pergunta.value = falha.dados.pergunta;
      errou.value = Boolean(resposta);
      tela.value = falha.dados.pausa ? TELAS.PAUSA : TELAS.PERGUNTA;
    } else if (falha.status === 410 || falha.status === 404) {
      tela.value = falha.dados.linkNovo ? TELAS.LINK_NOVO : TELAS.PEDIR;
    } else {
      tela.value = navigator.onLine ? TELAS.NAO_ABRIU : TELAS.SEM_CONEXAO;
    }
  } finally {
    enviando.value = false;
  }
};
const trocar = () => {
  const { tipo, outra } = pergunta.value;
  pergunta.value = { tipo: outra, outra: tipo };
  errou.value = false;
};
// A mensagem pronta leva o código deste pedido: quando ela chega, o link novo sai sozinho. Sem o código, ela pede à
// corretora do mesmo jeito.
const receberNovo = async () => {
  abrindoWhatsapp.value = true;
  const mensagem = await insistir(() => pedirLinkNovo(props.publico, segredo))
    .then(({ codigo }) => tm('LINK_NOVO.MENSAGEM', { codigo }))
    .catch(() => tm('PEDIR.MENSAGEM'));
  window.location.href = linkDoWhatsapp(props.whatsapp, mensagem);
  await esperar(ESPERAS[1]);
  abrindoWhatsapp.value = false;
};
const recarregar = () => {
  tela.value = TELAS.ABRINDO;
  tentar();
};
const voltouOSinal = () => {
  if (tela.value === TELAS.SEM_CONEXAO) recarregar();
  clearTimeout(releitura);
  if (tela.value === TELAS.SEGUROS) reler();
};

onMounted(() => {
  window.addEventListener('online', voltouOSinal);
  telaLarga.addEventListener('change', mudarDeTamanho);
  if (props.publico && segredo) tentar();
  else tela.value = TELAS.PEDIR;
});
onBeforeUnmount(() => {
  clearTimeout(releitura);
  window.removeEventListener('online', voltouOSinal);
  telaLarga.removeEventListener('change', mudarDeTamanho);
});
</script>

<template>
  <div class="flex min-h-screen w-full flex-col items-center bg-bk-page">
    <main
      class="flex w-full flex-1 flex-col gap-4 px-4 pb-4 pt-6 md:flex-none md:gap-6 md:py-12"
      :class="
        tela === TELAS.SEGUROS && varios ? 'max-w-md md:max-w-3xl' : 'max-w-md'
      "
    >
      <Cabecalho :marca="marca" />
      <p
        v-if="tela === TELAS.ABRINDO"
        role="status"
        data-abrindo
        class="m-0 flex items-center justify-center gap-2 py-12 text-base text-bk-medium"
      >
        <span
          class="i-lucide-loader-circle size-6 animate-spin text-[var(--brand)] motion-reduce:animate-none"
          aria-hidden="true"
        />
        {{ tm('ABRINDO') }}
      </p>
      <Pergunta
        v-else-if="tela === TELAS.PERGUNTA"
        :tipo="pergunta.tipo"
        :outra="pergunta.outra || ''"
        :errou="errou"
        :enviando="enviando"
        :falar="pedirAjuda"
        @responder="tentar"
        @trocar="trocar"
      />
      <Recado
        v-else-if="tela === TELAS.PAUSA"
        icone="i-lucide-headset"
        :titulo="tm('PAUSA.TITULO')"
        :texto="tm(whatsapp ? 'PAUSA.TEXTO' : 'PEDIR.TEXTO_SEM_BOTAO')"
        :botao="whatsapp ? tm('FALAR') : ''"
        icone-do-botao="i-ri-whatsapp-line"
        :href="pedirAjuda"
      />
      <Recado
        v-else-if="tela === TELAS.SEGUROS && !dados.seguros.length"
        icone="i-lucide-shield"
        :titulo="tm('SEM_SEGUROS.TITULO')"
        :texto="tm('SEM_SEGUROS.TEXTO')"
        :botao="falar ? tm('FALAR') : ''"
        icone-do-botao="i-ri-whatsapp-line"
        :href="falar"
      />
      <template v-else-if="tela === TELAS.SEGUROS">
        <h1 class="m-0 text-2xl font-bold leading-tight text-bk-strong">
          {{ titulo }}
        </h1>
        <div class="flex items-start gap-6">
          <ul
            v-for="(coluna, lado) in colunas"
            :key="lado"
            class="m-0 flex min-w-0 flex-1 list-none flex-col gap-4 p-0 md:gap-6"
          >
            <CartaoDoSeguro
              v-for="seguro in coluna"
              :key="seguro.id"
              :seguro="seguro"
              :whatsapp="whatsapp"
              :pdf="enderecoDoPdf(publico, seguro.id)"
            />
          </ul>
        </div>
        <div
          v-if="falar"
          data-falar
          class="sticky bottom-0 -mx-4 -mb-4 mt-auto border-0 border-t border-solid border-bk-line bg-bk-card px-4 pb-[max(0.75rem,env(safe-area-inset-bottom))] pt-3 md:static md:m-0 md:border-t-0 md:bg-transparent md:p-0"
          :class="{ 'md:w-[calc(50%-0.75rem)]': varios }"
        >
          <ActionButton
            :href="falar"
            variant="secondary"
            class="!py-2.5"
            external
          >
            <span class="i-ri-whatsapp-line size-6" aria-hidden="true" />
            {{ tm('FALAR') }}
          </ActionButton>
        </div>
      </template>
      <Recado
        v-else-if="tela === TELAS.LINK_NOVO && whatsapp"
        icone="i-lucide-link"
        :titulo="tm('LINK_NOVO.TITULO')"
        :texto="tm('LINK_NOVO.TEXTO')"
        :botao="tm(abrindoWhatsapp ? 'LINK_NOVO.ABRINDO' : 'LINK_NOVO.BOTAO')"
        icone-do-botao="i-ri-whatsapp-line"
        :ocupado="abrindoWhatsapp"
        @acao="receberNovo"
      />
      <Recado
        v-else-if="tela === TELAS.LINK_NOVO || tela === TELAS.PEDIR"
        icone="i-lucide-link"
        :titulo="tm('PEDIR.TITULO')"
        :texto="tm(whatsapp ? 'PEDIR.TEXTO' : 'PEDIR.TEXTO_SEM_BOTAO')"
        :botao="whatsapp ? tm('PEDIR.BOTAO') : ''"
        icone-do-botao="i-ri-whatsapp-line"
        :href="linkDoWhatsapp(whatsapp, tm('PEDIR.MENSAGEM'))"
      />
      <Recado
        v-else-if="tela === TELAS.SEM_CONEXAO"
        icone="i-lucide-wifi-off"
        :titulo="tm('SEM_CONEXAO.TITULO')"
        :texto="tm('SEM_CONEXAO.TEXTO')"
        :botao="tm('TENTAR')"
        @acao="recarregar"
      />
      <Recado
        v-else
        icone="i-lucide-refresh-cw"
        :titulo="tm('NAO_ABRIU.TITULO')"
        :texto="tm(whatsapp ? 'NAO_ABRIU.TEXTO' : 'NAO_ABRIU.TEXTO_SEM_BOTAO')"
        :botao="tm('TENTAR')"
        :falar="pedirAjuda"
        @acao="recarregar"
      />
    </main>
  </div>
</template>
