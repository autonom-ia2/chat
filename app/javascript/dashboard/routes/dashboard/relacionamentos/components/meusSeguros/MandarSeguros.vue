<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import MeusSegurosAPI from 'dashboard/api/meusSeguros';
import { quandoFoi } from '../../meusSeguros/quando';
import BotaoMandarSeguros from './BotaoMandarSeguros.vue';

// #4145 — o botão que manda ao cliente o link da página com os seguros dele, na
// conversa e na ficha. Quem decide se ele aparece é o servidor: pessoa sem
// seguro na página, conta sem a carteira ou quem não pode editar a pessoa não
// vê nada, e a leitura que falhou também não mostra um botão que não anda.
const props = defineProps({
  pessoaId: { type: Number, required: true },
  nome: { type: String, default: '' },
  largo: { type: Boolean, default: false },
});

const { t, locale } = useI18n();
const tm = (chave, valores) => t(`MEUS_SEGUROS_ENVIO.${chave}`, valores);

const dados = ref(null);
const mandando = ref(false);
const cpfInvalido = ref(false);

const primeiroNome = computed(() => props.nome.trim().split(' ')[0]);
const ultimo = computed(() => {
  if (!dados.value?.ultimo) return null;
  const { como, quando } = dados.value.ultimo;
  const [chave, valores] = quandoFoi(quando, locale.value.replace('_', '-'));
  return { como, quando: tm(chave, valores) };
});

// Trocou de pessoa no meio do caminho: a resposta é da anterior.
const receber = (id, { data }) => {
  if (id === props.pessoaId) dados.value = data;
};
const ler = async id => {
  try {
    receber(id, await MeusSegurosAPI.ver(id));
  } catch {
    if (id === props.pessoaId) dados.value = null;
  }
};

const RECUSAS = {
  sem_telefone: 'AVISOS.SEM_TELEFONE',
};
const recusou = falha => {
  const codigo = falha.response?.data?.error;
  cpfInvalido.value = codigo === 'cpf_invalido';
  if (cpfInvalido.value) return;
  useAlert(tm(RECUSAS[codigo] || 'AVISOS.NAO_DEU'));
  ler(props.pessoaId);
};

const mandar = async corpo => {
  const id = props.pessoaId;
  mandando.value = true;
  cpfInvalido.value = false;
  // Aberta já no toque: depois da resposta, o navegador barraria a janela.
  const janela = dados.value.peloMeu ? window.open('', '_blank') : null;
  try {
    const resposta = await MeusSegurosAPI.mandar(id, corpo);
    const { abrir } = resposta.data;
    if (abrir && janela) janela.location.href = abrir;
    else if (abrir) window.location.href = abrir;
    else {
      janela?.close();
      useAlert(tm('AVISOS.ENVIADO'));
    }
    receber(id, resposta);
  } catch (falha) {
    janela?.close();
    recusou(falha);
  } finally {
    mandando.value = false;
  }
};

const cancelar = async () => {
  const id = props.pessoaId;
  try {
    receber(id, await MeusSegurosAPI.cancelar(id));
    useAlert(tm('AVISOS.CANCELADO'));
  } catch {
    useAlert(tm('AVISOS.NAO_DEU_CANCELAR'));
  }
};

watch(
  () => props.pessoaId,
  id => {
    dados.value = null;
    cpfInvalido.value = false;
    ler(id);
  },
  { immediate: true }
);
</script>

<template>
  <BotaoMandarSeguros
    v-if="dados?.aparece"
    :key="pessoaId"
    :nome="primeiroNome"
    :pelo-meu="dados.peloMeu || ''"
    :falta-dado="dados.faltaDado"
    :ultimo="ultimo"
    :mandando="mandando"
    :cpf-invalido="cpfInvalido"
    :largo="largo"
    @mandar="mandar"
    @cancelar="cancelar"
  />
  <span v-else hidden />
</template>
