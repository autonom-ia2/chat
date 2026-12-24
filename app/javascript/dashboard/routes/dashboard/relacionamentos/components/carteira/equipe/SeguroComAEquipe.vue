<script setup>
import { computed, ref, useTemplateRef, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { isSendableTemplate } from '@chatwoot/utils';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import { ABRIR_MODELOS_DO_WHATSAPP } from 'dashboard/components-next/conversa-canal/pele';
import { useCriarMensagemPronta } from 'dashboard/components-next/NovaConversa/useCriarMensagemPronta';
import { useCompletaNaConversa } from 'dashboard/routes/dashboard/campaigns/modelos/conversa/useCompletaNaConversa';
import { sairDaSelecao } from 'dashboard/components-next/conversa-canal/encaminhar/selecaoParaEncaminhar';
import { vaiNaConversa } from 'dashboard/store/modules/inboxes/conversationTemplates';
import { emitter } from 'shared/helpers/mitt';
import { carteiraFonteReal } from '../../../fonte/carteiraFonteReal';
import { destinoDoCard } from '../../../carteira/cardNoCrm';
import { chaveDaRecusa } from '../../../carteira/recusas';
import { useAnexarPdf } from '../../../carteira/useAnexarPdf';
import { useSeguroComAEquipe } from '../../../carteira/useSeguroComAEquipe';
import { useTextosDoSeguro } from '../../../carteira/useTextosDoSeguro';
import { useVerPdf } from '../../../carteira/useVerPdf';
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
// A faixa já diz que passaram as 24 horas e o que fazer, ou que é só esperar: o
// aviso geral da conversa não repete, nem pede outro modelo.
const emit = defineEmits(['cuidaDoPrazo']);

const NAO_DEU = 'RELACIONAMENTOS_CARTEIRA.GAVETA.AVISOS.NAO_DEU';
// O seguro já está na carteira, e só o PDF dele falta.
const SO_O_PDF = ['SEM_PDF', 'PDF_DE_OUTRO'];
// Quem responde o cliente é a pessoa.
const DA_PESSOA = ['falhou', 'falta'];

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

// Um passo novo, ou outro PDF, é outra pergunta: o que foi visto era da
// anterior.
const vistoEm = ref('');
const pergunta = computed(() =>
  [dados.value?.evento, dados.value?.pdf].join(':')
);
const visto = computed(() => vistoEm.value === pergunta.value);

// Passadas as 24 horas do WhatsApp oficial, só um modelo de mensagem chama o
// cliente. O que a equipe já mandou não é pedido de novo. Nos outros canais não
// há modelo: a faixa diz sempre que a resposta espera o cliente escrever
// (#4147).
const prazoDoModelo = computed(() =>
  Boolean(dados.value?.foraDoPrazo && dados.value.porModelo)
);
const faltaChamar = computed(() =>
  Boolean(prazoDoModelo.value && !dados.value.chamado)
);
watch(
  () => {
    if (!dados.value?.foraDoPrazo) return false;
    const { estado, porModelo } = dados.value;
    return !porModelo || !DA_PESSOA.includes(estado);
  },
  cuida => emit('cuidaDoPrazo', cuida),
  { immediate: true }
);
// O botão só abre a escolha quando ela tem o que mostrar: a mesma lista dela
// (TemplatesPicker). O que o WhatsApp ainda analisa não vai.
const { opcoes: daConversa } = useCompletaNaConversa(
  computed(() => props.conversa.inbox_id)
);
const modelosDaConversa = useMapGetter(
  'inboxes/getConversationWhatsAppTemplates'
);
const modelosDaCaixa = useMapGetter('inboxes/getWhatsAppTemplates');
const EM_ANALISE = ['PENDING', 'IN_APPEAL'];
// Só vale esperar o que, aprovado, vai aparecer na escolha.
const vaiServir = template => {
  const aprovado = { ...template, status: 'APPROVED' };
  return (
    EM_ANALISE.includes(template.status?.toUpperCase()) &&
    isSendableTemplate(aprovado) &&
    vaiNaConversa(aprovado, daConversa.value)
  );
};
const modelo = computed(() => {
  const caixa = props.conversa.inbox_id;
  if (modelosDaConversa.value(caixa, daConversa.value).length) return 'pronto';
  const todos = modelosDaCaixa.value(caixa);
  return Array.isArray(todos) && todos.some(vaiServir)
    ? 'em_analise'
    : 'nenhum';
});
const { podeCriar, irCriar } = useCriarMensagemPronta();
// No modo seleção do encaminhar, a caixa de resposta, que abre a escolha do
// modelo, está escondida.
const chamar = () => {
  sairDaSelecao();
  emitter.emit(ABRIR_MODELOS_DO_WHATSAPP);
};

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
const escolher = async ({ id, documento, apoliceId }) => {
  const recusa = await agir('cliente', {
    cliente: id,
    documento,
    visto: apoliceId,
  });
  documentoErrado.value = recusa === 'documento_invalido';
  if (recusa === null) quem.value?.fechar();
  else if (!documentoErrado.value) useAlert(t(NAO_DEU));
};

// Guardar o seguro que falta. A janela acompanha a leitura e fecha sozinha
// quando não há mais o que perguntar nela.
const guardando = ref(false);
const pdfs = ref([]);
const enviandoPdf = ref(false);
const etapa = computed(() => {
  if (enviandoPdf.value) return 'guardando';
  if (dados.value?.estado === 'lendo') return 'lendo';
  if (dados.value?.estado !== 'pedindo') return '';
  if (dados.value.motivo === 'FALTA_DADO') return 'falta';
  return ['QUEM', 'SEM_SEGURO', ...SO_O_PDF].includes(dados.value.motivo)
    ? 'escolher'
    : '';
});
const buscarPdfs = async () => {
  try {
    pdfs.value = await arquivos();
  } catch {
    pdfs.value = [];
  }
};
const abrirGuardar = async () => {
  quem.value?.fechar();
  guardando.value = true;
  pdfs.value = [];
  if (etapa.value !== 'falta') await buscarPdfs();
  // A pergunta pode ter acabado enquanto a lista vinha.
  if (etapa.value) guardar.value?.abrir();
  else guardando.value = false;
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
let conferindo = '';
const pdfPronto = () => tentar('pronto', { evento: evento.value });
const abrirGaveta = () => {
  mudou.value = false;
  carregou.value = false;
  evento.value = dados.value.evento;
  conferindo = pergunta.value;
  seguroAberto.value = dados.value.apoliceId;
};
const fecharGaveta = () => {
  if (seguroAberto.value === null) return;
  seguroAberto.value = null;
  if (soLer.value) {
    if (carregou.value) vistoEm.value = conferindo;
  } else if (mudou.value) pdfPronto();
};
// "Este PDF é só deste seguro?": ele abre noutra aba, e a resposta espera aqui.
const verPdf = useVerPdf(fonte);
const abrirOPdf = async () => {
  const esta = pergunta.value;
  const falha = await verPdf(dados.value.apoliceId);
  if (falha) useAlert(falha);
  else vistoEm.value = esta;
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
  try {
    anexar.value?.abrir(await fonte.seguro(dados.value.apoliceId));
  } catch {
    useAlert(t(NAO_DEU));
  }
};

// Falta só o PDF certo: um toque no que o cliente mandou, ou no do aparelho. Sem
// nenhum na conversa, é o diálogo de sempre.
const doAparelho = useAnexarPdf(fonte);
const abrirPdf = async () => {
  evento.value = dados.value.evento;
  await buscarPdfs();
  if (!etapa.value) return;
  if (!pdfs.value.length) {
    await abrirAnexar();
    return;
  }
  guardando.value = true;
  guardar.value?.abrir();
};
const guardarDoAparelho = async arquivo => {
  enviandoPdf.value = true;
  doAparelho.comecar({ id: dados.value.apoliceId });
  if (await doAparelho.guardar(arquivo)) await pdfPronto();
  else useAlert(t(doAparelho.erro.value));
  enviandoPdf.value = false;
};
const receberPdf = escolhido => {
  if (!SO_O_PDF.includes(dados.value?.motivo)) tentar('ler', escolhido);
  else if (escolhido.anexoId) tentar('anexar', escolhido);
  else guardarDoAparelho(escolhido.arquivo);
};

const AO_RESOLVER = {
  QUEM: () => {
    documentoErrado.value = false;
    quem.value?.abrir();
  },
  CONFERIR: () => tentar('confirmar'),
  SEM_SEGURO: abrirGuardar,
  FALTA_DADO: abrirGuardar,
  SEM_PDF: abrirPdf,
  PDF_DE_OUTRO: abrirPdf,
  PDF_DIFERENTE: abrirGaveta,
  PDF_NAO_CONFIRMADO: () => tentar('confirmar', { visto: dados.value.pdf }),
};
const AO_VER = { CONFERIR: abrirGaveta, PDF_NAO_CONFIRMADO: abrirOPdf };

// O que muda a resposta do servidor sem passar por aqui: uma mensagem nova, ou a
// que o canal não entregou, a conversa mudar de mão ou de situação.
watch(
  () => [
    props.conversa.messages?.at(-1)?.id,
    props.conversa.messages?.filter(({ status }) => status === 'failed').length,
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
      :pergunta="dados.pergunta || ''"
      :seguro="seguro"
      :segurado="dados.segurado || ''"
      :visto="visto"
      :tem-seguro="Boolean(dados.apoliceId)"
      :outro-nome="dados.outroNome"
      :outro-documento="dados.outroDocumento"
      :nao-leu="dados.naoLeu"
      :pode-desfazer="dados.podeDesfazer"
      :fora-do-prazo="dados.foraDoPrazo"
      :por-modelo="dados.porModelo"
      :pode-responder="conversa.can_reply !== false"
      :falta-chamar="faltaChamar"
      :modelo="modelo"
      :pode-criar-modelo="podeCriar"
      :ocupado="ocupado"
      @resolver="AO_RESOLVER[dados.motivo]()"
      @ver="AO_VER[dados.motivo]()"
      @nao-e="tentar('nao_e')"
      @desfazer="tentar('desfazer')"
      @tentar="tentar('tentar')"
      @chamar="chamar"
      @criar-modelo="irCriar(conversa.inbox_id)"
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
      :so-o-pdf="SO_O_PDF.includes(dados?.motivo)"
      :outro-pdf="dados?.motivo === 'PDF_DE_OUTRO'"
      :nome="nome"
      :arquivos="pdfs"
      :nao-leu="dados?.naoLeu"
      :faltam="dados?.faltam"
      :ocupado="ocupado"
      @arquivo="receberPdf"
      @completar="tentar('completar', { campos: $event })"
      @fechou="guardando = false"
    />
    <DialogoAnexarPdf ref="anexar" :fonte="fonte" @guardado="pdfPronto" />
    <GavetaDoSeguro
      :apolice-id="seguroAberto"
      :fonte="fonteDaGaveta"
      :pode-editar="!soLer"
      :voltar="soLer ? t('SEGURO_COM_A_EQUIPE.CONFERIR.VOLTAR') : ''"
      @fechar="fecharGaveta"
      @mudou="mudou = true"
      @abrir-seguro="abrirNova"
      @abrir-segurado="abrirSegurado"
      @abrir-card="abrirCard"
    />
  </div>
</template>
