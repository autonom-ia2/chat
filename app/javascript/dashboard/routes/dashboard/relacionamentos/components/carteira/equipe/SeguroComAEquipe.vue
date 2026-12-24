<script setup>
import { computed, ref, useTemplateRef, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { carteiraFonteReal } from '../../../fonte/carteiraFonteReal';
import { destinoDoCard } from '../../../carteira/cardNoCrm';
import { chaveDaRecusa } from '../../../carteira/recusas';
import { useSeguroComAEquipe } from '../../../carteira/useSeguroComAEquipe';
import { useTextosDoSeguro } from '../../../carteira/useTextosDoSeguro';
import DialogoAnexarPdf from '../DialogoAnexarPdf.vue';
import GavetaDoSeguro from '../GavetaDoSeguro.vue';
import FaixaDoSeguro from './FaixaDoSeguro.vue';
import GuardarOSeguro from './GuardarOSeguro.vue';
import QuemEOCliente from './QuemEOCliente.vue';

// #4148 — a faixa do seguro na conversa e o que cada botão dela abre. Quem diz
// o motivo, e se ele ainda vale, é o servidor. Montada por conversa (`key`).
const props = defineProps({
  conversa: { type: Object, required: true },
});

const NAO_DEU = 'RELACIONAMENTOS_CARTEIRA.GAVETA.AVISOS.NAO_DEU';

const { t } = useI18n();
const router = useRouter();
const textos = useTextosDoSeguro();
const fonte = carteiraFonteReal();
const { dados, ocupado, carregar, agir, clientes, arquivos } =
  useSeguroComAEquipe(props.conversa.id);
const quem = useTemplateRef('quem');
const guardar = useTemplateRef('guardar');
const anexar = useTemplateRef('anexar');

// Sem letra, o nome é o próprio número do telefone.
const nome = computed(() => {
  const primeiro = (props.conversa.meta?.sender?.name || '')
    .trim()
    .split(' ')[0];
  return primeiro.toLowerCase() === primeiro.toUpperCase() ? '' : primeiro;
});
const escrever = seguro =>
  [textos.tipo(seguro), seguro.seguradora, seguro.bem]
    .filter(Boolean)
    .join(' · ');
const seguro = computed(() =>
  dados.value?.seguro?.tipo ? escrever(dados.value.seguro) : ''
);

// Um passo novo é outra pergunta: o que foi visto era da anterior.
const vistoEm = ref(null);
const visto = computed(() => vistoEm.value === dados.value?.evento);

const tentar = async (acao, corpo) => {
  const recusa = await agir(acao, corpo);
  if (recusa === null) return true;
  useAlert(t(chaveDaRecusa(recusa, NAO_DEU)));
  return false;
};

// Quem é este cliente?
const documentoErrado = ref(false);
const buscar = async termo => {
  const achados = await clientes(termo);
  return {
    haMais: achados.haMais,
    clientes: achados.clientes.map(cliente => ({
      ...cliente,
      seguro: escrever(cliente.seguro),
    })),
  };
};
const escolher = async ({ id, documento }) => {
  const recusa = await agir('cliente', { cliente: id, documento });
  documentoErrado.value = recusa === 'documento_invalido';
  if (recusa === null) quem.value?.fechar();
  else if (!documentoErrado.value) useAlert(t(NAO_DEU));
};

// Guardar o seguro que falta. A janela acompanha a leitura e fecha sozinha
// quando não há mais o que perguntar nela.
const guardando = ref(false);
const pdfs = ref([]);
const etapa = computed(() => {
  if (dados.value?.estado === 'lendo') return 'lendo';
  if (dados.value?.estado !== 'pedindo') return '';
  if (dados.value.motivo === 'FALTA_DADO') return 'falta';
  return ['QUEM', 'SEM_SEGURO'].includes(dados.value.motivo) ? 'escolher' : '';
});
const abrirGuardar = async () => {
  quem.value?.fechar();
  guardando.value = true;
  try {
    pdfs.value = etapa.value === 'falta' ? [] : await arquivos();
  } catch {
    pdfs.value = [];
  }
  guardar.value?.abrir();
};
watch(etapa, nova => {
  if (guardando.value && !nova) guardar.value?.fechar();
});

// O PDF do seguro que já está na carteira: o diálogo e a gaveta de sempre.
const seguroAberto = ref(null);
const soLer = computed(() => dados.value?.motivo === 'CONFERIR');
const mudou = ref(false);
// Conferindo de quem é o seguro, o nome no alto da gaveta seria o da ficha, que
// é a dúvida: ele daria a resposta. E só conta como visto o que abriu.
const carregou = ref(false);
const fonteDaGaveta = {
  ...fonte,
  seguro: async id => {
    const aberto = await fonte.seguro(id);
    carregou.value = true;
    if (!soLer.value) return aberto;
    return {
      ...aberto,
      segurado: {
        ...aberto.segurado,
        nome: t('SEGURO_COM_A_EQUIPE.CONFERIR.SEM_NOME_NO_SEGURO'),
      },
    };
  },
};
// O passo que o PDF resolve: a faixa pode reler enquanto a pessoa está nele.
const evento = ref(null);
const pdfPronto = () => tentar('pronto', { evento: evento.value });
const abrirGaveta = () => {
  mudou.value = false;
  carregou.value = false;
  evento.value = dados.value.evento;
  seguroAberto.value = dados.value.apoliceId;
};
const fecharGaveta = () => {
  if (seguroAberto.value === null) return;
  seguroAberto.value = null;
  if (soLer.value) {
    if (carregou.value) vistoEm.value = evento.value;
  } else if (mudou.value) pdfPronto();
};
// A apólice nova que nasceu do PDF: a gaveta mostra ela, com o aviso.
const abrirNova = id => {
  mudou.value = true;
  seguroAberto.value = id;
};
const abrirSegurado = ({ tipo, id }) =>
  router.push({
    ...(tipo === 'empresa'
      ? { name: 'relacionamentos_empresa', params: { companyId: id } }
      : { name: 'relacionamentos_pessoa', params: { contactId: id } }),
    query: { apolice: String(seguroAberto.value) },
  });
const abrirCard = cardId => router.push(destinoDoCard(cardId));
const abrirAnexar = async () => {
  evento.value = dados.value.evento;
  try {
    anexar.value?.abrir(await fonte.seguro(dados.value.apoliceId));
  } catch {
    useAlert(t(NAO_DEU));
  }
};

const AO_RESOLVER = {
  QUEM: () => {
    documentoErrado.value = false;
    quem.value?.abrir();
  },
  CONFERIR: () => tentar('confirmar'),
  SEM_SEGURO: abrirGuardar,
  FALTA_DADO: abrirGuardar,
  SEM_PDF: abrirAnexar,
  PDF_DIFERENTE: abrirGaveta,
};

// O que muda a resposta do servidor sem passar por aqui: uma mensagem nova, a
// conversa mudar de mão ou de situação.
watch(
  () => [
    props.conversa.messages?.at(-1)?.id,
    props.conversa.meta?.assignee?.id,
    props.conversa.status,
  ],
  carregar,
  { immediate: true }
);
</script>

<template>
  <div>
    <FaixaDoSeguro
      v-if="dados"
      :motivo="dados.motivo"
      :estado="dados.estado"
      :nome="nome || t('SEGURO_COM_A_EQUIPE.SEM_NOME')"
      :seguro="seguro"
      :segurado="dados.segurado || ''"
      :visto="visto"
      :tem-seguro="Boolean(dados.apoliceId)"
      :outro-nome="dados.outroNome"
      :outro-documento="dados.outroDocumento"
      :nao-leu="dados.naoLeu"
      :pode-desfazer="dados.podeDesfazer"
      :ocupado="ocupado"
      @resolver="AO_RESOLVER[dados.motivo]()"
      @ver="abrirGaveta"
      @nao-e="tentar('nao_e')"
      @desfazer="tentar('desfazer')"
      @tentar="tentar('tentar')"
    />
    <QuemEOCliente
      ref="quem"
      :buscar="buscar"
      :ocupado="ocupado"
      :documento-errado="documentoErrado"
      :pode-guardar="dados?.podeGuardar"
      @escolheu="escolher"
      @corrigindo="documentoErrado = false"
      @guardar="abrirGuardar"
    />
    <GuardarOSeguro
      ref="guardar"
      :etapa="etapa || 'lendo'"
      :nome="nome"
      :arquivos="pdfs"
      :nao-leu="dados?.naoLeu"
      :faltam="dados?.faltam"
      :ocupado="ocupado"
      @arquivo="tentar('ler', $event)"
      @completar="tentar('completar', { campos: $event })"
      @fechou="guardando = false"
    />
    <DialogoAnexarPdf ref="anexar" :fonte="fonte" @guardado="pdfPronto" />
    <GavetaDoSeguro
      :apolice-id="seguroAberto"
      :fonte="fonteDaGaveta"
      :pode-editar="!soLer"
      @fechar="fecharGaveta"
      @mudou="mudou = true"
      @abrir-seguro="abrirNova"
      @abrir-segurado="abrirSegurado"
      @abrir-card="abrirCard"
    />
  </div>
</template>
