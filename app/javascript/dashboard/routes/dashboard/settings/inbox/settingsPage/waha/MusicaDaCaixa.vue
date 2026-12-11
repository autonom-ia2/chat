<script setup>
// Música de espera da caixa (#3512), na aba Ligações: lê e troca no servidor. O desenho fica no MusicaDeEspera.
// Só aparece com o motor que põe em espera e para quem gerencia a caixa (o atendente nunca vê a música).
// Trocar: o navegador converte para WAV 16 kHz mono (paraWav16k) e o servidor só aceita depois do sim do motor; com
// erro, a música anterior continua tocando para o cliente.
import { computed, onBeforeUnmount, onMounted, ref } from 'vue';
import LigacoesWahaAPI from 'dashboard/api/ligacoesWaha';
import MusicaDeEspera from './MusicaDeEspera.vue';
import { LONGA, paraWav16k } from './paraWav16k';

const props = defineProps({
  inbox: { type: Object, required: true },
  telaNova: { type: Boolean, default: false },
});

const dados = ref(null);
const situacao = ref('padrao');
const tocando = ref(false);
let player = null;

const ERRO_DO_SERVIDOR = { formato: 'erro_formato', longa: 'erro_longa' };

const mostrar = data => {
  dados.value = data;
  situacao.value = data.propria ? 'propria' : 'padrao';
};

const ler = async () => {
  try {
    const { data } = await LigacoesWahaAPI.musica(props.inbox.id);
    mostrar(data);
  } catch (_) {
    dados.value = null;
  }
};

const visivel = computed(
  () => dados.value?.disponivel && dados.value?.pode_mudar
);

const doisDigitos = n => String(n).padStart(2, '0');
const duracao = computed(() => {
  const total = dados.value?.duracao_segundos;
  if (!Number.isFinite(total)) return '';
  return `${Math.floor(total / 60)}:${doisDigitos(total % 60)}`;
});

const parar = () => {
  player?.pause();
  tocando.value = false;
};

const ouvir = () => {
  if (tocando.value) {
    parar();
    return;
  }
  if (!dados.value?.ouvir_url) return;
  player = new Audio(dados.value.ouvir_url);
  player.onended = () => {
    tocando.value = false;
  };
  player.play().catch(() => {
    tocando.value = false;
  });
  tocando.value = true;
};

const trocar = async arquivo => {
  parar();
  situacao.value = 'preparando';
  let wav;
  try {
    ({ wav } = await paraWav16k(arquivo));
  } catch (erro) {
    situacao.value = erro.message === LONGA ? 'erro_longa' : 'erro_formato';
    return;
  }
  try {
    const { data } = await LigacoesWahaAPI.trocarMusica(
      props.inbox.id,
      wav,
      arquivo.name
    );
    mostrar(data);
    situacao.value = 'pronta';
  } catch (erro) {
    situacao.value =
      ERRO_DO_SERVIDOR[erro?.response?.data?.error] || 'erro_envio';
  }
};

const voltarParaPadrao = async () => {
  parar();
  situacao.value = 'preparando';
  try {
    const { data } = await LigacoesWahaAPI.apagarMusica(props.inbox.id);
    mostrar(data);
  } catch (_) {
    situacao.value = 'erro_envio';
  }
};

onMounted(ler);
onBeforeUnmount(parar);
</script>

<template>
  <div>
    <MusicaDeEspera
      v-if="visivel"
      :situacao="situacao"
      :propria="Boolean(dados.propria)"
      :nome-do-arquivo="dados.nome || ''"
      :duracao="duracao"
      :tocando="tocando"
      :pode-ouvir="Boolean(dados.ouvir_url)"
      :tela-nova="telaNova"
      @ouvir="ouvir"
      @trocar="trocar"
      @voltar-para-padrao="voltarParaPadrao"
    />
  </div>
</template>
