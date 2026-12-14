<script setup>
// #3669 — a parte "Mais ajustes" da tela do canal conectado: o que sobrou da aba "Configurações" (nome e foto, quando o
// cliente escreve de novo, o nome que o cliente vê, a central de ajuda), a aba "Configuração" inteira recolhida em
// "Para quem cuida da tecnologia" e apagar o canal, com a mesma janela da lista.
// Regra de salvar: escolha salva na hora, com "Salvo · Desfazer"; texto salva no botão do próprio cartão. Cada cartão
// manda só os campos dele (#3669, A25): nada de mandar a tela inteira e desfazer o que outra parte acabou de salvar.
// A saudação mora em "Horário e mensagens"; a aparência do chat do site, em "No seu site".
import {
  computed,
  nextTick,
  onBeforeUnmount,
  onMounted,
  reactive,
  ref,
  watch,
} from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import { shouldBeUrl } from 'shared/helpers/Validators';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import InboxesAPI from 'dashboard/api/inboxes';
import ChoiceSelect from 'dashboard/components-next/choice-select/ChoiceSelect.vue';
import AccessToken from 'dashboard/routes/dashboard/settings/profile/AccessToken.vue';
import LogoDoCanal from '../canais/LogoDoCanal.vue';
import ApagarCanalDialog from '../canais/ApagarCanalDialog.vue';
import PedirAjudaAEquipe from '../canais/conectar/PedirAjudaAEquipe.vue';
import SalvoComDesfazer from './SalvoComDesfazer.vue';
import { ajustesDoCanal } from './ajustesDoCanal';
import { contaLigada, fraseDaConexao } from './quemConectou';

const props = defineProps({
  inbox: { type: Object, required: true },
  // inbox_manage (ou administrador): muda nome, foto, escolhas e apaga o canal.
  podeMudar: { type: Boolean, default: false },
  // integration_manage: troca o endereço que recebe as mensagens da API e as credenciais do técnico (#2027).
  podeIntegracoes: { type: Boolean, default: false },
  // token_manage: troca o segredo da API (#2027).
  podeSegredos: { type: Boolean, default: false },
  // O canal tem a aba "Configuração" de sempre (vem no slot "tecnico").
  temTecnico: { type: Boolean, default: false },
  // Quem chega por um link do técnico (aviso do topo, link antigo da aba "Configuração") já encontra o técnico aberto.
  abrirTecnico: { type: Boolean, default: false },
});

const P = 'CANAIS_DE_ATENDIMENTO.CANAL.MAIS_AJUSTES';
const { t, locale } = useI18n();
const store = useStore();
const router = useRouter();
const portais = useMapGetter('portals/allPortals');
const usuario = useMapGetter('getCurrentUser');

const ajustes = computed(() => ajustesDoCanal(props.inbox));
// Onde o cliente vê o perfil de outro lugar: a resposta ("onde eu mudo?") vem no subtítulo do cartão, antes do campo.
const PERFIL_DE_FORA = [
  'WHATSAPP',
  'OFICIAL',
  'INSTAGRAM',
  'FACEBOOK',
  'TELEGRAM',
];
const perfilDeFora = computed(() =>
  PERFIL_DE_FORA.includes(ajustes.value.tipoDoNome)
);
const somenteVer = computed(() => !props.podeMudar);

const enviar = campos =>
  store.dispatch('inboxes/updateInbox', {
    id: props.inbox.id,
    formData: false,
    ...campos,
  });

// Uma escolha que salva na hora. `salvo` é o que o servidor tem; `valor`, o que a tela mostra (fica o que a pessoa
// escolheu mesmo quando não deu para salvar). "Desfazer" manda de volta o que era. Escolha feita enquanto a anterior
// ainda salva não se perde: fica na fila e vai assim que a anterior volta (só a última conta).
const SEM_FILA = Symbol('sem fila');
const escolhaNaHora = (ler, campos) => {
  const escolha = reactive({
    valor: ler(),
    salvo: ler(),
    anterior: null,
    estado: '',
    falhas: 0,
  });
  let ultima = null;
  let fila = SEM_FILA;
  const mandar = async pedido => {
    ultima = pedido;
    escolha.valor = pedido.novo;
    escolha.estado = 'salvando';
    try {
      await enviar(campos(pedido.novo));
      escolha.falhas = 0;
      escolha.anterior = pedido.desfazendo ? null : escolha.salvo;
      escolha.salvo = pedido.novo;
      escolha.estado = pedido.desfazendo ? 'desfeito' : 'salvo';
    } catch {
      escolha.falhas += 1;
      escolha.estado = 'erro';
    }
    const proxima = fila;
    fila = SEM_FILA;
    if (proxima === SEM_FILA) return;
    // Não deu: a tela fica com a última escolha, e "Tentar de novo" manda ela.
    if (escolha.estado === 'erro') {
      ultima = { novo: proxima };
      escolha.valor = proxima;
      return;
    }
    if (proxima === escolha.salvo) {
      escolha.valor = proxima;
      return;
    }
    mandar({ novo: proxima });
  };
  escolha.escolher = novo => {
    if (somenteVer.value) return;
    if (escolha.estado === 'salvando') {
      fila = novo;
      escolha.valor = novo;
      return;
    }
    if (novo === escolha.salvo && escolha.estado !== 'erro') {
      escolha.valor = novo;
      return;
    }
    mandar({ novo });
  };
  escolha.desfazer = () =>
    escolha.anterior !== null &&
    mandar({ novo: escolha.anterior, desfazendo: true });
  escolha.tentar = () => ultima && mandar(ultima);
  escolha.recarregar = () => {
    fila = SEM_FILA;
    Object.assign(escolha, {
      valor: ler(),
      salvo: ler(),
      anterior: null,
      estado: '',
      falhas: 0,
    });
  };
  return escolha;
};

// Um texto que salva no botão do cartão. Sem "Desfazer": o que era continua no campo até a pessoa salvar.
// `pode`: quem pode salvar este texto. `sujo`: o campo ainda difere do que o servidor tem; se a pessoa digitou durante o
// envio, a volta não diz "Salvo" e o botão continua valendo para o que falta.
const textoNoBotao = (salvarAgora, { pode, sujo }) => {
  const texto = reactive({ estado: '', falhas: 0 });
  texto.salvar = async () => {
    if (!pode() || texto.estado === 'salvando') return;
    texto.estado = 'salvando';
    try {
      await salvarAgora();
      texto.falhas = 0;
      texto.estado = sujo() ? '' : 'salvo';
    } catch {
      texto.falhas += 1;
      texto.estado = 'erro';
    }
  };
  // A pessoa mexeu no campo: some o "Salvo" (ou o erro), menos no meio do envio.
  texto.editou = () => {
    if (texto.estado !== 'salvando') texto.estado = '';
  };
  return texto;
};
const podeMudarTexto = () => !somenteVer.value;

// --- Nome e foto ---------------------------------------------------------------------------------------------------
const nome = ref(props.inbox.name || '');
const nomeVazio = computed(() => !nome.value.trim());
const tocouNoNome = ref(false);
// A foto salva na hora, como as escolhas: "Salvo · Desfazer" traz a de antes de volta. Para isso a tela guarda uma cópia
// da foto de antes. Sem conseguir a cópia, tirar a foto pede confirmação: a foto nunca some sem volta.
const SEM_VOLTA = Symbol('sem volta');
const previaDaFoto = ref('');
const fotoTirada = ref(false);
const entradaDaFoto = ref(null);
const fotoAtual = computed(() => {
  if (previaDaFoto.value) return previaDaFoto.value;
  if (fotoTirada.value) return '';
  return props.inbox.avatar_url || '';
});
const nomeMudou = computed(
  () => nome.value.trim() !== (props.inbox.name || '')
);
const trocarPrevia = url => {
  if (previaDaFoto.value) URL.revokeObjectURL(previaDaFoto.value);
  previaDaFoto.value = url;
};
onBeforeUnmount(() => trocarPrevia(''));
const nomeEFoto = textoNoBotao(() => enviar({ name: nome.value.trim() }), {
  pode: podeMudarTexto,
  sujo: () => nomeMudou.value,
});
const salvarNomeEFoto = () => {
  tocouNoNome.value = true;
  if (nomeVazio.value) return;
  nomeEFoto.salvar();
};

const foto = reactive({
  estado: '',
  falhas: 0,
  anterior: SEM_VOLTA,
  confirmarTirar: false,
  // Foto nova que espera a confirmação: sem cópia da de antes, trocar também não tem volta.
  confirmarTrocar: null,
});
// Na pergunta de trocar, a pessoa vê a foto nova antes de decidir.
const previaDaTroca = ref('');
watch(
  () => foto.confirmarTrocar,
  arquivo => {
    if (previaDaTroca.value) URL.revokeObjectURL(previaDaTroca.value);
    previaDaTroca.value = arquivo ? URL.createObjectURL(arquivo) : '';
  }
);
onBeforeUnmount(() => {
  if (previaDaTroca.value) URL.revokeObjectURL(previaDaTroca.value);
});
const caixaDaPergunta = ref(null);
// A pergunta aparece no lugar do botão tocado: o foco vai para a saída segura ("Manter a foto").
const focarPergunta = () =>
  nextTick(() =>
    caixaDaPergunta.value?.querySelector('[data-manter-foto]')?.focus()
  );
const fotoPodeDesfazer = computed(() => foto.anterior !== SEM_VOLTA);
let ultimaFoto = null;
// Cópia da foto que está no canal agora: um arquivo, null (o canal está sem foto) ou SEM_VOLTA (não deu para ler).
// A foto do canal chega como miniatura de 250 px, por um redirecionamento ao storage (outro domínio, que pode não
// liberar a leitura). A cópia vem do arquivo original pela rota "proxy" do ActiveStorage, servida pelo próprio painel.
const enderecoDoOriginal = url => {
  const endereco = new URL(url, window.location.origin);
  const partes = endereco.pathname.split('/');
  const inicio = partes.indexOf('representations');
  if (inicio < 1 || partes[inicio - 1] !== 'active_storage') return endereco;
  // representations/redirect/:id/:variacao/*arquivo, representations/proxy/... ou representations/:id/:variacao/*arquivo.
  const resto = partes.slice(inicio + 1);
  if (['redirect', 'proxy'].includes(resto[0])) resto.shift();
  const [idAssinado, , ...nomeDoArquivo] = resto;
  const caminho = [
    ...partes.slice(0, inicio),
    'blobs',
    'proxy',
    idAssinado,
    ...nomeDoArquivo,
  ].join('/');
  // Pelo endereço do próprio painel: o host das URLs do ActiveStorage pode ser outro, e aí o navegador barraria a leitura.
  return new URL(caminho, window.location.origin);
};
const nomeDoArquivoEm = endereco => {
  const ultimo = endereco.pathname.split('/').pop();
  try {
    return decodeURIComponent(ultimo) || 'foto';
  } catch {
    return 'foto';
  }
};
const copiaDaFotoAtual = async () => {
  const url = fotoAtual.value;
  if (!url) return null;
  try {
    const endereco = enderecoDoOriginal(url);
    const resposta = await fetch(endereco);
    if (!resposta.ok) return SEM_VOLTA;
    const conteudo = await resposta.blob();
    return new File([conteudo], nomeDoArquivoEm(endereco), {
      type: conteudo.type,
    });
  } catch {
    return SEM_VOLTA;
  }
};
// `arquivo` null tira a foto. `antes` é o que "Desfazer" traz de volta.
const mandarFoto = async pedido => {
  ultimaFoto = pedido;
  foto.estado = 'salvando';
  try {
    if (pedido.arquivo) {
      await store.dispatch('inboxes/updateInbox', {
        id: props.inbox.id,
        avatar: pedido.arquivo,
      });
    } else {
      await store.dispatch('inboxes/deleteInboxAvatar', props.inbox.id);
    }
    trocarPrevia(pedido.arquivo ? URL.createObjectURL(pedido.arquivo) : '');
    fotoTirada.value = !pedido.arquivo;
    foto.falhas = 0;
    foto.anterior = pedido.desfazendo ? SEM_VOLTA : pedido.antes;
    foto.estado = pedido.desfazendo ? 'desfeito' : 'salvo';
  } catch {
    foto.falhas += 1;
    foto.estado = 'erro';
  }
};
const escolherFoto = () => entradaDaFoto.value?.click();
// A cópia leva um instante: se a pessoa abriu outro canal nesse meio tempo, nada é enviado.
const copiaNaMesmaCaixa = async () => {
  const caixa = props.inbox.id;
  const antes = await copiaDaFotoAtual();
  return caixa === props.inbox.id ? antes : undefined;
};
const fotoEscolhida = async evento => {
  const [arquivo] = evento.target.files || [];
  evento.target.value = '';
  if (!arquivo || somenteVer.value || foto.estado === 'salvando') return;
  foto.confirmarTirar = false;
  foto.confirmarTrocar = null;
  foto.estado = 'salvando';
  const antes = await copiaNaMesmaCaixa();
  if (antes === undefined) return;
  if (antes === SEM_VOLTA) {
    foto.estado = '';
    foto.confirmarTrocar = arquivo;
    focarPergunta();
    return;
  }
  mandarFoto({ arquivo, antes });
};
const tirarFoto = async () => {
  if (somenteVer.value || foto.estado === 'salvando') return;
  foto.confirmarTrocar = null;
  foto.estado = 'salvando';
  const antes = await copiaNaMesmaCaixa();
  if (antes === undefined) return;
  if (antes === SEM_VOLTA) {
    foto.estado = '';
    foto.confirmarTirar = true;
    focarPergunta();
    return;
  }
  mandarFoto({ arquivo: null, antes });
};
// A pergunta some com o botão que tinha o foco: ele volta para o botão da foto, e o teclado não se perde.
const voltarFocoParaFoto = () =>
  nextTick(() =>
    document.querySelector('[data-mais-ajustes] [data-trocar-foto]')?.focus()
  );
const tirarFotoSemVolta = () => {
  foto.confirmarTirar = false;
  voltarFocoParaFoto();
  mandarFoto({ arquivo: null, antes: SEM_VOLTA });
};
const trocarFotoSemVolta = () => {
  const arquivo = foto.confirmarTrocar;
  foto.confirmarTrocar = null;
  voltarFocoParaFoto();
  if (arquivo) mandarFoto({ arquivo, antes: SEM_VOLTA });
};
const manterFoto = () => {
  foto.confirmarTirar = false;
  foto.confirmarTrocar = null;
  voltarFocoParaFoto();
};
const desfazerFoto = () =>
  fotoPodeDesfazer.value &&
  mandarFoto({ arquivo: foto.anterior, desfazendo: true });
const tentarFoto = () => ultimaFoto && mandarFoto(ultimaFoto);

// --- Quando o cliente escreve de novo ------------------------------------------------------------------------------
const escreveDeNovo = escolhaNaHora(
  () => Boolean(props.inbox.lock_to_single_conversation),
  valor => ({ lock_to_single_conversation: valor })
);
const opcoesEscreveDeNovo = computed(() => [
  {
    valor: false,
    titulo: t(`${P}.ESCREVE_DE_NOVO.NOVA`),
    apoio: t(`${P}.ESCREVE_DE_NOVO.NOVA_APOIO`),
  },
  {
    valor: true,
    titulo: t(`${P}.ESCREVE_DE_NOVO.MESMA`),
    apoio: t(`${P}.ESCREVE_DE_NOVO.MESMA_APOIO`),
  },
]);

// --- Nome que o cliente vê nas respostas ---------------------------------------------------------------------------
const nomeDaEmpresa = ref(props.inbox.business_name || '');
const semNomeDaEmpresa = computed(() => !nomeDaEmpresa.value.trim());
const pessoaNoExemplo = computed(
  () =>
    (usuario.value?.available_name || usuario.value?.name || '').split(' ')[0]
);
const nomeNasRespostas = escolhaNaHora(
  () => props.inbox.sender_name_type || 'friendly',
  valor => ({ sender_name_type: valor })
);
// O padrão óbvio do nome da empresa é o nome da conta: um toque e ele vale, com "Salvo · Desfazer".
const getConta = useMapGetter('accounts/getAccount');
const nomeDaConta = computed(() =>
  (
    getConta.value?.(Number(router.currentRoute.value.params.accountId))
      ?.name || ''
  ).trim()
);
// No chat do site o nome do canal é o do topo do chat, que o cliente também vê: o mesmo toque troca os dois, e o
// Desfazer devolve os dois (o nome do canal volta ao que era antes do toque).
// O "de antes" é o nome que o servidor tem, nunca um rascunho do campo.
let nomeAntesDoAtalho = props.inbox.name || '';
// Rascunho no nome do topo não é apagado pelo atalho: o campo só acompanha quando estava igual ao servidor.
let topoAcompanha = false;
// O que o campo do topo tinha quando o atalho mandou: se a pessoa digitou no meio do envio, a volta não apaga.
let topoNoEnvio = '';
const trocaOTopo = computed(() => ajustes.value.tipoDoNome === 'SITE');
// O topo leva o nome da conta só no "Usar"; o Desfazer devolve o topo de antes do toque, nunca o nome antigo da empresa.
// Compara com o nome que o "Usar" mandou, não com o da conta agora (que pode mudar entre o toque e um "Tentar de novo").
let nomeDoAtalho = '';
const topoPara = valor =>
  valor && valor === nomeDoAtalho ? valor : nomeAntesDoAtalho;
const empresaDaConta = escolhaNaHora(
  () => props.inbox.business_name || '',
  valor => {
    if (!trocaOTopo.value) return { business_name: valor || null };
    return { business_name: valor || null, name: topoPara(valor) };
  }
);
// Enquanto o "Usar" mostra o erro dele, os exemplos mostram o que vale de fato, não o nome que não salvou.
const empresaNoExemplo = computed(() => {
  const empresa =
    empresaDaConta.estado === 'erro'
      ? empresaDaConta.salvo
      : nomeDaEmpresa.value.trim();
  return empresa || props.inbox.name || '';
});
const opcoesNomeNasRespostas = computed(() => [
  {
    valor: 'friendly',
    titulo: t(`${P}.NOME_NAS_RESPOSTAS.PESSOA`),
    apoio: pessoaNoExemplo.value
      ? t(`${P}.NOME_NAS_RESPOSTAS.PESSOA_EXEMPLO`, {
          pessoa: pessoaNoExemplo.value,
          empresa: empresaNoExemplo.value,
        })
      : empresaNoExemplo.value,
  },
  {
    valor: 'professional',
    titulo: t(`${P}.NOME_NAS_RESPOSTAS.EMPRESA`),
    apoio: empresaNoExemplo.value,
  },
]);
watch(
  () => empresaDaConta.salvo,
  (valor, antes) => {
    const doAtalho = ['salvo', 'desfeito'].includes(empresaDaConta.estado);
    const semRascunho = topoAcompanha && nome.value.trim() === topoNoEnvio;
    if (!trocaOTopo.value || !semRascunho || !doAtalho || valor === antes)
      return;
    nome.value = topoPara(valor);
  }
);
// O atalho (Usar, Desfazer, Tentar de novo) põe no campo o que ele manda; digitar não passa por aqui.
const pelaEmpresaDaConta = acao => () => {
  // Sem rascunho: o campo do topo está igual ao servidor ou ao nome que o próprio "Usar" pôs nele.
  topoAcompanha =
    !nomeMudou.value ||
    (!!nomeDoAtalho &&
      empresaDaConta.salvo === nomeDoAtalho &&
      nome.value.trim() === nomeDoAtalho);
  topoNoEnvio = nome.value.trim();
  acao();
  nomeDaEmpresa.value = empresaDaConta.valor;
};
const desfazerEmpresaDaConta = pelaEmpresaDaConta(() =>
  empresaDaConta.desfazer()
);
const tentarEmpresaDaConta = pelaEmpresaDaConta(() => empresaDaConta.tentar());
// Compara com o que o servidor confirmou. Enquanto o atalho salva ou mostra o erro dele, o botão Salvar fica de fora:
// um caminho só ("Salvo · Desfazer" ou "Tentar de novo"), nunca os dois.
const empresaMudou = computed(
  () => nomeDaEmpresa.value.trim() !== empresaDaConta.salvo
);
const mostraSalvarEmpresa = computed(
  () =>
    empresaMudou.value && !['salvando', 'erro'].includes(empresaDaConta.estado)
);
// Mudou fora desta tela (outra aba, outra pessoa): o valor novo vale, e o campo acompanha se não tinha rascunho.
watch(
  () => props.inbox.business_name,
  novo => {
    const valor = novo || '';
    if (empresaDaConta.estado === 'salvando' || valor === empresaDaConta.salvo)
      return;
    if (nomeDaEmpresa.value.trim() === empresaDaConta.salvo)
      nomeDaEmpresa.value = valor;
    Object.assign(empresaDaConta, { valor, salvo: valor, anterior: null });
  }
);
const sugestaoDaEmpresa = computed(
  () => !somenteVer.value && semNomeDaEmpresa.value && !!nomeDaConta.value
);
const usarNomeDaConta = pelaEmpresaDaConta(() => {
  nomeAntesDoAtalho = props.inbox.name || '';
  nomeDoAtalho = nomeDaConta.value;
  empresaDaConta.escolher(nomeDaConta.value);
});
const empresa = textoNoBotao(
  async () => {
    const valor = nomeDaEmpresa.value.trim();
    await enviar({ business_name: valor || null });
    // O texto salvo passa a ser o "de antes" do atalho: o Desfazer dele não traz de volta um valor velho.
    Object.assign(empresaDaConta, {
      valor,
      salvo: valor,
      anterior: null,
      estado: '',
    });
  },
  { pode: podeMudarTexto, sujo: () => empresaMudou.value }
);
const editouEmpresa = () => {
  empresa.editou();
  if (empresaDaConta.estado !== 'salvando') empresaDaConta.estado = '';
};

// --- Central de ajuda (só no chat do site) -------------------------------------------------------------------------
const centralDeAjuda = escolhaNaHora(
  () => props.inbox.help_center?.slug || '',
  slug => ({
    portal_id: portais.value.find(portal => portal.slug === slug)?.id || null,
  })
);
const semCentral = computed(() => !portais.value.length);
const criarCentral = computed(() => ({
  name: 'portals_new',
  params: { accountId: router.currentRoute.value.params.accountId },
}));
const opcoesDaCentral = computed(() => [
  { value: '', label: t(`${P}.CENTRAL_DE_AJUDA.NENHUMA`) },
  ...portais.value.map(portal => ({ value: portal.slug, label: portal.name })),
]);

// --- Mais opções (recolhido) -----------------------------------------------------------------------------------------
const temOpcoes = computed(
  () => ajustes.value.escreveDeNovo || ajustes.value.centralDeAjuda
);
const opcoesAbertas = ref(false);
// Fechado, o cartão diz o que vale hoje: a pessoa só abre se quiser mudar.
const resumoDasOpcoes = computed(() =>
  [
    ajustes.value.escreveDeNovo &&
      t(`${P}.OPCOES.RESUMO_ESCREVE`, {
        opcao: escreveDeNovo.valor
          ? t(`${P}.OPCOES.ESCREVE_MESMA`)
          : t(`${P}.OPCOES.ESCREVE_NOVA`),
      }),
    ajustes.value.centralDeAjuda &&
      t(`${P}.OPCOES.RESUMO_CENTRAL`, {
        central:
          opcoesDaCentral.value.find(
            opcao => opcao.value === centralDeAjuda.valor
          )?.label || '',
      }),
  ].filter(Boolean)
);

// --- Para quem cuida da tecnologia ---------------------------------------------------------------------------------
const tecnicoAberto = ref(props.abrirTecnico);
watch(
  () => props.abrirTecnico,
  abrir => {
    if (abrir) tecnicoAberto.value = true;
  }
);
// #3717: o perfil do Instagram e o robô do Telegram, com quem conectou e quando. Quem conectou só vem na caixa aberta
// (GET da caixa, para quem pode ver o canal); enquanto não chega, ou se não vier, a linha mostra só a conta.
const conta = computed(() => contaLigada(props.inbox));
const quemConectou = ref(null);
// A tela troca de caixa sem remontar: a resposta de uma caixa que já saiu da tela não vale.
const lerQuemConectou = () => {
  if (!conta.value) return;
  const pedida = props.inbox.id;
  InboxesAPI.show(pedida)
    .then(({ data }) => {
      if (pedida === props.inbox.id) {
        quemConectou.value = data?.quem_conectou || null;
      }
    })
    .catch(() => {});
};
onMounted(lerQuemConectou);
watch(
  () => props.inbox.id,
  () => {
    quemConectou.value = null;
    lerQuemConectou();
  }
);
// A conta fica parada na primeira linha; quem conectou entra embaixo quando chega, sem reescrever o que já estava lá.
const quemELigou = computed(() => {
  if (!conta.value) return '';
  const frase = fraseDaConexao({
    quem: quemConectou.value,
    idioma: locale?.value,
    fuso: props.inbox.timezone,
  });
  return frase
    ? t(`${P}.TECNICO.${conta.value.tipo}.${frase.chave}`, frase.valores)
    : '';
});
const mostraTecnico = computed(
  () => props.temTecnico || ajustes.value.apiDeSempre || Boolean(conta.value)
);
// O WhatsApp oficial só manda os códigos (provider_config) para o administrador: os outros leem a quem pedir.
const codigosSoDoAdministrador = computed(
  () =>
    props.inbox.channel_type === 'Channel::Whatsapp' &&
    !props.inbox.provider_config
);
const travaDoTecnico = computed(
  () => !props.podeMudar && !props.podeIntegracoes
);
const enderecoDaApi = ref(props.inbox.webhook_url || '');
const enderecoInvalido = computed(
  () => Boolean(enderecoDaApi.value) && !shouldBeUrl(enderecoDaApi.value)
);
const enderecoMudou = computed(
  () => enderecoDaApi.value.trim() !== (props.inbox.webhook_url || '')
);
// O endereço é da conexão: quem cuida das integrações salva, mesmo sem poder mudar o resto (update_connection?, #2027).
const endereco = textoNoBotao(
  () => enviar({ channel: { webhook_url: enderecoDaApi.value.trim() } }),
  { pode: () => props.podeIntegracoes, sujo: () => enderecoMudou.value }
);
const salvarEndereco = () => {
  if (enderecoInvalido.value) return;
  endereco.salvar();
};
const copiarSegredo = async valor => {
  await copyTextToClipboard(valor);
  useAlert(
    t('INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_WEBHOOK_SECRET.COPY_SUCCESS')
  );
};
const trocarSegredo = async () => {
  const deu = await store.dispatch('inboxes/resetSecret', props.inbox.id);
  useAlert(
    t(
      deu
        ? 'INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_WEBHOOK_SECRET.RESET_SUCCESS'
        : 'INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_WEBHOOK_SECRET.RESET_ERROR'
    )
  );
};

// --- Apagar ---------------------------------------------------------------------------------------------------------
const janelaDeApagar = ref(null);
const pedirParaApagar = () => janelaDeApagar.value?.abrir(props.inbox);
// #3762: o aviso do mesmo número (Depois de 24 horas do oficial) traz quem muda até aqui com ?apagar=1: o Apagar já
// aparece na tela, em foco e em destaque, com a frase que diz por que ela está aqui, enquanto estiver nesta parte.
const cartaoDeApagar = ref(null);
const destacarApagar = ref(false);
onMounted(async () => {
  if (router.currentRoute.value.query?.apagar !== '1' || !props.podeMudar)
    return;
  destacarApagar.value = true;
  await nextTick();
  const cartao = cartaoDeApagar.value;
  cartao?.scrollIntoView?.({ block: 'center', behavior: 'smooth' });
  cartao?.querySelector('[data-apagar-canal]')?.focus({ preventScroll: true });
});
// Apagou: volta para a lista, onde o aviso "apagado" aparece.
const apagou = () =>
  router.push({
    name: 'settings_inbox_list',
    params: { accountId: router.currentRoute.value.params.accountId },
  });

// Outro canal na mesma tela (o endereço mudou de id): tudo volta ao que o servidor tem.
watch(
  () => props.inbox.id,
  () => {
    // O destaque do Apagar (#3762) é do canal que o aviso abriu, não do próximo.
    destacarApagar.value = false;
    nome.value = props.inbox.name || '';
    tocouNoNome.value = false;
    trocarPrevia('');
    fotoTirada.value = false;
    Object.assign(foto, {
      estado: '',
      falhas: 0,
      anterior: SEM_VOLTA,
      confirmarTirar: false,
      confirmarTrocar: null,
    });
    ultimaFoto = null;
    opcoesAbertas.value = false;
    nomeDaEmpresa.value = props.inbox.business_name || '';
    enderecoDaApi.value = props.inbox.webhook_url || '';
    nomeEFoto.estado = '';
    empresa.estado = '';
    empresaDaConta.recarregar();
    nomeAntesDoAtalho = props.inbox.name || '';
    endereco.estado = '';
    [escreveDeNovo, nomeNasRespostas, centralDeAjuda].forEach(escolha =>
      escolha.recarregar()
    );
  }
);

const CARTAO =
  'relative flex flex-col gap-5 p-6 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6';
const SUBBLOCO = 'relative flex flex-col gap-5 pt-6 border-t border-n-weak';
const CAMPO =
  'reset-base w-full px-3 text-base border-0 min-h-11 rounded-xl bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-strong placeholder:text-n-slate-10 focus:outline-none focus:ring-2 focus:ring-n-blue-9 disabled:bg-n-alpha-1 disabled:text-n-slate-11 disabled:cursor-not-allowed !mb-0';
const BOTAO_PRINCIPAL =
  'inline-flex items-center justify-center gap-2 px-5 text-sm font-semibold text-white transition min-h-11 rounded-xl bg-n-blue-9 hover:bg-n-blue-10 disabled:opacity-50 disabled:cursor-not-allowed focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11';
// Opção marcada que não salvou: vermelha e com "Não salvo", para ninguém sair achando que valeu.
const naoSalvou = (escolha, opcao) =>
  escolha.estado === 'erro' && escolha.valor === opcao.valor;
// Quem só vê: a escolha aparece como os outros campos travados (fundo cinza, como EscolhaEmCartoes travada), sem o azul
// de "toque aqui".
const classeDaOpcao = (escolha, opcao) => {
  const escolhida = escolha.valor === opcao.valor;
  if (somenteVer.value)
    return escolhida
      ? 'cursor-default ring-2 ring-n-slate-8 bg-n-alpha-2'
      : 'cursor-default ring-1 ring-n-slate-6 bg-n-alpha-1';
  const hover = naoSalvou(escolha, opcao) ? '' : 'hover:ring-n-blue-8';
  if (naoSalvou(escolha, opcao))
    return 'cursor-pointer ring-2 ring-n-ruby-9 bg-n-ruby-2';
  if (escolhida)
    return `cursor-pointer ring-2 ring-n-blue-9 bg-n-blue-2 ${hover}`;
  return `cursor-pointer ring-1 ring-n-weak dark:ring-n-slate-6 ${hover}`;
};
// A bolinha da opção: vermelha se não salvou, cinza para quem só vê, azul para quem muda.
const anelDaBolinha = (escolha, opcao) => {
  if (naoSalvou(escolha, opcao)) return 'ring-n-ruby-9';
  if (escolha.valor !== opcao.valor) return 'ring-n-slate-8';
  return somenteVer.value ? 'ring-n-slate-10' : 'ring-n-blue-9';
};
const pontoDaBolinha = (escolha, opcao) => {
  if (naoSalvou(escolha, opcao)) return 'bg-n-ruby-9';
  return somenteVer.value ? 'bg-n-slate-10' : 'bg-n-blue-9';
};
const rotuloDe = (opcoes, valor) => {
  const opcao = opcoes.find(item => (item.valor ?? item.value) === valor);
  return opcao?.titulo ?? opcao?.label ?? '';
};
const continua = valendo =>
  valendo ? t(`${P}.SALVO.CONTINUA`, { valendo }) : '';

const BOTAO_CONTORNO =
  'inline-flex items-center justify-center gap-2 px-4 text-sm font-semibold transition min-h-11 rounded-xl bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-strong hover:bg-n-alpha-2 disabled:opacity-50 disabled:cursor-not-allowed focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11';
</script>

<template>
  <div class="flex flex-col gap-6 mx-6 max-w-4xl" data-mais-ajustes>
    <!-- Nome e foto -->
    <section
      :class="CARTAO"
      aria-labelledby="ajustes-nome-e-foto"
      data-cartao="nome"
    >
      <div class="flex flex-col gap-1">
        <h3
          id="ajustes-nome-e-foto"
          class="m-0 text-lg font-semibold text-n-slate-12"
        >
          {{ $t(`${P}.NOME_E_FOTO.TITULO`) }}
        </h3>
        <p
          v-if="perfilDeFora"
          class="m-0 text-sm text-n-slate-11"
          data-cliente-ve
        >
          {{ $t(`${P}.NOME_E_FOTO.CLIENTE_VE.${ajustes.tipoDoNome}`) }}
        </p>
        <PedirAjudaAEquipe
          v-if="ajustes.tipoDoNome === 'OFICIAL' && !somenteVer"
          discreto
          prefixo="CANAIS_DE_ATENDIMENTO.CANAL.SUPORTE"
          motivo="PERFIL"
          :rotulo="$t(`${P}.NOME_E_FOTO.PEDIR_TROCA`)"
          :caixa="inbox"
        />
      </div>
      <div class="flex flex-wrap items-center gap-4">
        <span
          class="grid overflow-hidden rounded-full size-20 shrink-0 place-items-center bg-n-alpha-1 ring-1 ring-inset ring-n-weak"
          data-foto
        >
          <img
            v-if="fotoAtual"
            :src="fotoAtual"
            alt=""
            class="object-cover size-full"
          />
          <LogoDoCanal v-else :caixa="inbox" class="!bg-transparent !ring-0" />
        </span>
        <template v-if="!somenteVer">
          <input
            ref="entradaDaFoto"
            type="file"
            accept="image/png, image/jpeg, image/gif, image/webp"
            class="sr-only"
            tabindex="-1"
            aria-hidden="true"
            data-entrada-da-foto
            @change="fotoEscolhida"
          />
          <button
            type="button"
            :class="BOTAO_CONTORNO"
            data-trocar-foto
            @click="escolherFoto"
          >
            <span class="i-lucide-image-up size-4" aria-hidden="true" />
            {{
              fotoAtual
                ? $t(`${P}.NOME_E_FOTO.TROCAR_FOTO`)
                : $t(`${P}.NOME_E_FOTO.POR_FOTO`)
            }}
          </button>
          <button
            v-if="fotoAtual"
            type="button"
            class="inline-flex items-center px-2 text-sm font-medium underline rounded min-h-11 text-n-slate-11 underline-offset-2 hover:text-n-ruby-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            data-tirar-foto
            @click="tirarFoto"
          >
            {{ $t(`${P}.NOME_E_FOTO.REMOVER_FOTO`) }}
          </button>
        </template>
      </div>
      <div
        v-if="foto.confirmarTirar || foto.confirmarTrocar"
        ref="caixaDaPergunta"
        role="alert"
        class="flex flex-col gap-3 p-4 -mt-1 rounded-xl bg-n-alpha-1"
        data-confirmar-tirar-foto
      >
        <div class="flex items-center gap-3">
          <img
            v-if="previaDaTroca"
            :src="previaDaTroca"
            alt=""
            class="object-cover rounded-full size-12 shrink-0 ring-1 ring-inset ring-n-weak"
            data-previa-da-troca
          />
          <p class="m-0 text-sm text-n-slate-12">
            {{
              foto.confirmarTrocar
                ? $t(`${P}.NOME_E_FOTO.CONFIRMAR_TROCAR`)
                : $t(`${P}.NOME_E_FOTO.CONFIRMAR_TIRAR`)
            }}
          </p>
        </div>
        <div class="flex flex-wrap gap-3">
          <button
            type="button"
            :class="BOTAO_CONTORNO"
            data-manter-foto
            @click="manterFoto"
          >
            {{ $t(`${P}.NOME_E_FOTO.MANTER_FOTO`) }}
          </button>
          <button
            type="button"
            class="inline-flex items-center px-2 text-sm font-semibold rounded-lg min-h-11 text-n-ruby-11 hover:bg-n-ruby-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-ruby-9"
            data-tirar-foto-sem-volta
            @click="
              foto.confirmarTrocar ? trocarFotoSemVolta() : tirarFotoSemVolta()
            "
          >
            {{
              foto.confirmarTrocar
                ? $t(`${P}.NOME_E_FOTO.TROCAR_SEM_VOLTA`)
                : $t(`${P}.NOME_E_FOTO.TIRAR_SEM_VOLTA`)
            }}
          </button>
        </div>
      </div>
      <SalvoComDesfazer
        v-if="!somenteVer"
        class="-mt-2"
        :estado="foto.estado"
        :pode-desfazer="fotoPodeDesfazer"
        :falhas="foto.falhas"
        :caixa="inbox"
        data-foto-salva
        @desfazer="desfazerFoto"
        @tentar="tentarFoto"
      />

      <div class="flex flex-col w-full max-w-xl gap-1.5">
        <label
          for="ajustes-nome-do-canal"
          class="text-sm font-medium text-n-slate-12"
        >
          {{
            ajustes.tipoDoNome === 'SITE'
              ? $t(`${P}.NOME_E_FOTO.NOME_SITE`)
              : $t(`${P}.NOME_E_FOTO.NOME`)
          }}
        </label>
        <p
          v-if="somenteVer"
          class="m-0 text-base text-n-slate-12 break-words"
          data-nome-do-canal-texto
        >
          {{ inbox.name }}
        </p>
        <input
          v-else
          id="ajustes-nome-do-canal"
          v-model="nome"
          type="text"
          maxlength="255"
          :disabled="somenteVer"
          :class="[CAMPO, tocouNoNome && nomeVazio ? '!ring-n-ruby-9' : '']"
          :aria-invalid="tocouNoNome && nomeVazio ? 'true' : undefined"
          aria-describedby="ajustes-nome-ajuda"
          data-nome-do-canal
          @blur="tocouNoNome = true"
          @input="nomeEFoto.editou"
        />
        <p
          v-if="tocouNoNome && nomeVazio"
          class="m-0 text-sm text-n-ruby-11"
          data-nome-vazio
        >
          {{ $t(`${P}.NOME_E_FOTO.NOME_VAZIO`) }}
        </p>
        <p id="ajustes-nome-ajuda" class="m-0 text-sm text-n-slate-11">
          {{ $t(`${P}.NOME_E_FOTO.AJUDA.${ajustes.tipoDoNome}`) }}
        </p>
      </div>
      <div
        v-if="!somenteVer && (nomeMudou || nomeEFoto.estado)"
        class="flex flex-col gap-3"
      >
        <div class="flex flex-wrap items-center gap-4">
          <button
            v-if="nomeMudou || nomeEFoto.estado === 'salvando'"
            type="button"
            :class="BOTAO_PRINCIPAL"
            :disabled="nomeEFoto.estado === 'salvando'"
            data-salvar-nome
            @click="salvarNomeEFoto"
          >
            {{ $t(`${P}.NOME_E_FOTO.SALVAR`) }}
          </button>
          <SalvoComDesfazer
            v-if="nomeEFoto.estado !== 'erro'"
            :estado="nomeEFoto.estado"
            :pode-desfazer="false"
          />
        </div>
        <SalvoComDesfazer
          v-if="nomeEFoto.estado === 'erro'"
          estado="erro"
          :falhas="nomeEFoto.falhas"
          :caixa="inbox"
          @tentar="salvarNomeEFoto"
        />
      </div>
    </section>

    <!-- Nome que o cliente vê nas respostas (chat do site e e-mail) -->
    <section
      v-if="ajustes.nomeNasRespostas"
      :class="CARTAO"
      aria-labelledby="ajustes-nome-nas-respostas"
      data-cartao="nome-nas-respostas"
    >
      <div class="flex flex-col gap-1">
        <h3
          id="ajustes-nome-nas-respostas"
          class="m-0 text-lg font-semibold text-n-slate-12"
        >
          {{ $t(`${P}.NOME_NAS_RESPOSTAS.TITULO`) }}
        </h3>
        <p class="m-0 text-sm text-n-slate-11">
          {{ $t(`${P}.NOME_NAS_RESPOSTAS.FRASE`) }}
        </p>
      </div>
      <div class="flex flex-col w-full max-w-xl gap-1.5">
        <label
          for="ajustes-nome-da-empresa"
          class="text-sm font-medium text-n-slate-12"
        >
          {{ $t(`${P}.NOME_NAS_RESPOSTAS.EMPRESA_NOME`) }}
        </label>
        <p
          v-if="somenteVer"
          class="m-0 text-base text-n-slate-12 break-words"
          data-nome-da-empresa-texto
        >
          {{
            inbox.business_name ||
            $t(`${P}.NOME_NAS_RESPOSTAS.SO_VER_SEM_EMPRESA`, {
              canal: inbox.name,
            })
          }}
        </p>
        <!-- Sem nome da empresa: o atalho "Usar o nome da conta" fica ao lado do campo, uma decisão só. -->
        <div v-else class="flex flex-col gap-2 sm:flex-row sm:items-center">
          <input
            id="ajustes-nome-da-empresa"
            v-model="nomeDaEmpresa"
            type="text"
            maxlength="255"
            :placeholder="$t(`${P}.NOME_NAS_RESPOSTAS.EMPRESA_PLACEHOLDER`)"
            :disabled="somenteVer"
            :class="[
              CAMPO,
              empresaDaConta.estado === 'erro' ? '!ring-2 !ring-n-ruby-9' : '',
            ]"
            :aria-invalid="
              empresaDaConta.estado === 'erro' ? 'true' : undefined
            "
            aria-describedby="ajustes-empresa-ajuda"
            data-nome-da-empresa
            @input="editouEmpresa"
          />
          <button
            v-if="sugestaoDaEmpresa"
            type="button"
            :class="BOTAO_CONTORNO"
            class="shrink-0"
            data-sugestao-empresa
            data-usar-nome-da-conta
            @click="usarNomeDaConta"
          >
            {{
              $t(`${P}.NOME_NAS_RESPOSTAS.USAR_CONTA`, { conta: nomeDaConta })
            }}
          </button>
        </div>
        <p
          v-if="!somenteVer"
          id="ajustes-empresa-ajuda"
          class="m-0 text-sm text-n-slate-11"
        >
          {{
            semNomeDaEmpresa
              ? $t(
                  trocaOTopo
                    ? `${P}.NOME_NAS_RESPOSTAS.EMPRESA_VAZIA_SITE`
                    : `${P}.NOME_NAS_RESPOSTAS.EMPRESA_VAZIA`,
                  { canal: inbox.name }
                )
              : $t(`${P}.NOME_NAS_RESPOSTAS.EMPRESA_AJUDA`)
          }}
        </p>
      </div>
      <SalvoComDesfazer
        v-if="!somenteVer"
        class="-mt-2"
        :estado="empresaDaConta.estado"
        :pode-desfazer="empresaDaConta.anterior !== null"
        :falhas="empresaDaConta.falhas"
        :escolha="empresaDaConta.valor"
        :aviso="
          $t(`${P}.SALVO.CLIENTE_CONTINUA`, {
            valendo: empresaDaConta.salvo || inbox.name,
          })
        "
        :caixa="inbox"
        data-empresa-da-conta
        @desfazer="desfazerEmpresaDaConta"
        @tentar="tentarEmpresaDaConta"
      />
      <div
        v-if="!somenteVer && (mostraSalvarEmpresa || empresa.estado)"
        class="flex flex-col gap-3"
      >
        <div class="flex flex-wrap items-center gap-4">
          <button
            v-if="mostraSalvarEmpresa || empresa.estado === 'salvando'"
            type="button"
            :class="BOTAO_PRINCIPAL"
            :disabled="empresa.estado === 'salvando'"
            data-salvar-empresa
            @click="empresa.salvar"
          >
            {{ $t(`${P}.NOME_NAS_RESPOSTAS.SALVAR_EMPRESA`) }}
          </button>
          <SalvoComDesfazer
            v-if="empresa.estado !== 'erro'"
            :estado="empresa.estado"
            :pode-desfazer="false"
          />
        </div>
        <SalvoComDesfazer
          v-if="empresa.estado === 'erro'"
          estado="erro"
          :falhas="empresa.falhas"
          :caixa="inbox"
          @tentar="empresa.salvar"
        />
      </div>

      <div
        role="radiogroup"
        aria-labelledby="ajustes-nome-nas-respostas"
        class="grid gap-3 sm:grid-cols-2"
      >
        <label
          v-for="opcao in opcoesNomeNasRespostas"
          :key="opcao.valor"
          class="relative flex items-start gap-3 p-4 transition rounded-xl ring-inset has-[:focus-visible]:outline has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-offset-2 has-[:focus-visible]:outline-n-blue-11"
          :class="classeDaOpcao(nomeNasRespostas, opcao)"
          :data-opcao="opcao.valor"
        >
          <input
            type="radio"
            name="ajustes-nome-nas-respostas"
            class="sr-only peer"
            :checked="nomeNasRespostas.valor === opcao.valor"
            :disabled="somenteVer"
            @change="nomeNasRespostas.escolher(opcao.valor)"
          />
          <span
            class="grid mt-0.5 rounded-full size-5 shrink-0 place-items-center ring-2 ring-inset"
            :class="anelDaBolinha(nomeNasRespostas, opcao)"
            aria-hidden="true"
          >
            <span
              v-if="nomeNasRespostas.valor === opcao.valor"
              class="rounded-full size-2.5"
              :class="pontoDaBolinha(nomeNasRespostas, opcao)"
            />
          </span>
          <span class="flex flex-col min-w-0 gap-0.5">
            <span
              class="flex flex-wrap items-center gap-2 text-base font-semibold text-n-slate-12"
            >
              {{ opcao.titulo }}
              <span
                v-if="naoSalvou(nomeNasRespostas, opcao)"
                class="text-xs font-semibold text-n-ruby-11"
                data-nao-salvo
              >
                {{ $t(`${P}.SALVO.NAO_SALVO`) }}
              </span>
            </span>
            <span class="text-sm break-words text-n-slate-11">
              {{ opcao.apoio }}
            </span>
          </span>
        </label>
      </div>
      <SalvoComDesfazer
        v-if="!somenteVer"
        :estado="nomeNasRespostas.estado"
        :pode-desfazer="nomeNasRespostas.anterior !== null"
        :falhas="nomeNasRespostas.falhas"
        :escolha="rotuloDe(opcoesNomeNasRespostas, nomeNasRespostas.valor)"
        :aviso="
          continua(rotuloDe(opcoesNomeNasRespostas, nomeNasRespostas.salvo))
        "
        :caixa="inbox"
        @desfazer="nomeNasRespostas.desfazer"
        @tentar="nomeNasRespostas.tentar"
      />
    </section>

    <!-- Mais opções: o que quase ninguém muda, recolhido, com o que vale hoje à vista -->
    <section
      v-if="temOpcoes"
      class="relative flex flex-col shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
      data-cartao="mais-opcoes"
    >
      <h3 class="m-0">
        <button
          type="button"
          class="flex items-center w-full gap-4 p-6 text-start rounded-2xl min-h-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          :aria-expanded="opcoesAbertas ? 'true' : 'false'"
          aria-controls="ajustes-opcoes"
          data-abrir-opcoes
          @click="opcoesAbertas = !opcoesAbertas"
        >
          <span class="flex flex-col flex-1 min-w-0 gap-1">
            <span class="text-base font-semibold text-n-slate-12">
              {{ $t(`${P}.OPCOES.TITULO`) }}
            </span>
            <span
              v-for="linha in resumoDasOpcoes"
              :key="linha"
              class="text-sm font-normal break-words text-n-slate-11"
              data-resumo-opcao
            >
              {{ linha }}
            </span>
          </span>
          <span
            class="i-lucide-chevron-down size-5 shrink-0 text-n-slate-11 transition-transform motion-reduce:transition-none"
            :class="{ 'rotate-180': opcoesAbertas }"
            aria-hidden="true"
          />
        </button>
      </h3>
      <div
        v-show="opcoesAbertas"
        id="ajustes-opcoes"
        class="flex flex-col gap-6 px-6 pb-6"
      >
        <!-- Quando o cliente escreve de novo -->
        <section
          v-if="ajustes.escreveDeNovo"
          :class="SUBBLOCO"
          aria-labelledby="ajustes-escreve-de-novo"
          data-cartao="escreve-de-novo"
        >
          <div class="flex flex-col gap-1">
            <h4
              id="ajustes-escreve-de-novo"
              class="m-0 text-base font-semibold text-n-slate-12"
            >
              {{ $t(`${P}.ESCREVE_DE_NOVO.TITULO`) }}
            </h4>
            <p class="m-0 text-sm text-n-slate-11">
              {{ $t(`${P}.ESCREVE_DE_NOVO.FRASE`) }}
            </p>
          </div>
          <div
            role="radiogroup"
            aria-labelledby="ajustes-escreve-de-novo"
            class="grid gap-3 sm:grid-cols-2"
          >
            <label
              v-for="opcao in opcoesEscreveDeNovo"
              :key="String(opcao.valor)"
              class="relative flex items-start gap-3 p-4 transition rounded-xl ring-inset has-[:focus-visible]:outline has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-offset-2 has-[:focus-visible]:outline-n-blue-11"
              :class="classeDaOpcao(escreveDeNovo, opcao)"
              :data-opcao="String(opcao.valor)"
            >
              <input
                type="radio"
                name="ajustes-escreve-de-novo"
                class="sr-only peer"
                :checked="escreveDeNovo.valor === opcao.valor"
                :disabled="somenteVer"
                @change="escreveDeNovo.escolher(opcao.valor)"
              />
              <span
                class="grid mt-0.5 rounded-full size-5 shrink-0 place-items-center ring-2 ring-inset"
                :class="anelDaBolinha(escreveDeNovo, opcao)"
                aria-hidden="true"
              >
                <span
                  v-if="escreveDeNovo.valor === opcao.valor"
                  class="rounded-full size-2.5"
                  :class="pontoDaBolinha(escreveDeNovo, opcao)"
                />
              </span>
              <span class="flex flex-col gap-0.5">
                <span
                  class="flex flex-wrap items-center gap-2 text-base font-semibold text-n-slate-12"
                >
                  {{ opcao.titulo }}
                  <span
                    v-if="naoSalvou(escreveDeNovo, opcao)"
                    class="text-xs font-semibold text-n-ruby-11"
                    data-nao-salvo
                  >
                    {{ $t(`${P}.SALVO.NAO_SALVO`) }}
                  </span>
                </span>
                <span class="text-sm text-n-slate-11">{{ opcao.apoio }}</span>
              </span>
            </label>
          </div>
          <SalvoComDesfazer
            v-if="!somenteVer"
            :estado="escreveDeNovo.estado"
            :pode-desfazer="escreveDeNovo.anterior !== null"
            :falhas="escreveDeNovo.falhas"
            :escolha="rotuloDe(opcoesEscreveDeNovo, escreveDeNovo.valor)"
            :aviso="
              continua(rotuloDe(opcoesEscreveDeNovo, escreveDeNovo.salvo))
            "
            :caixa="inbox"
            @desfazer="escreveDeNovo.desfazer"
            @tentar="escreveDeNovo.tentar"
          />
        </section>

        <!-- Central de ajuda (chat do site) -->
        <section
          v-if="ajustes.centralDeAjuda"
          :class="SUBBLOCO"
          aria-labelledby="ajustes-central"
          data-cartao="central-de-ajuda"
        >
          <div
            class="flex flex-col gap-4 sm:flex-row sm:items-start sm:justify-between"
          >
            <div class="flex flex-col gap-1">
              <h4
                id="ajustes-central"
                class="m-0 text-base font-semibold text-n-slate-12"
              >
                {{ $t(`${P}.CENTRAL_DE_AJUDA.TITULO`) }}
              </h4>
              <p class="m-0 text-sm text-n-slate-11">
                {{ $t(`${P}.CENTRAL_DE_AJUDA.FRASE`) }}
              </p>
              <p
                v-if="semCentral && !centralDeAjuda.valor"
                class="m-0 text-sm text-n-slate-11"
                data-sem-central
              >
                {{ $t(`${P}.CENTRAL_DE_AJUDA.SEM_CENTRAL`) }}
              </p>
            </div>
            <router-link
              v-if="semCentral && !centralDeAjuda.valor"
              :to="criarCentral"
              class="shrink-0"
              :class="BOTAO_CONTORNO"
              data-criar-central
            >
              <span class="i-lucide-plus size-4" aria-hidden="true" />
              {{ $t(`${P}.CENTRAL_DE_AJUDA.CRIAR`) }}
            </router-link>
            <ChoiceSelect
              v-else
              :model-value="centralDeAjuda.valor"
              class="sm:w-60 shrink-0"
              :aria-label="$t(`${P}.CENTRAL_DE_AJUDA.TITULO`)"
              :options="opcoesDaCentral"
              :disabled="somenteVer"
              @update:model-value="centralDeAjuda.escolher"
            />
          </div>
          <SalvoComDesfazer
            v-if="!somenteVer"
            :estado="centralDeAjuda.estado"
            :pode-desfazer="centralDeAjuda.anterior !== null"
            :falhas="centralDeAjuda.falhas"
            :escolha="rotuloDe(opcoesDaCentral, centralDeAjuda.valor)"
            :aviso="continua(rotuloDe(opcoesDaCentral, centralDeAjuda.salvo))"
            :caixa="inbox"
            @desfazer="centralDeAjuda.desfazer"
            @tentar="centralDeAjuda.tentar"
          />
        </section>
      </div>
    </section>

    <!-- Para quem cuida da tecnologia -->
    <section
      v-if="mostraTecnico"
      class="flex flex-col shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
      data-cartao="tecnico"
    >
      <h3 class="m-0">
        <button
          type="button"
          class="flex items-center w-full gap-4 p-6 text-start rounded-2xl min-h-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          :aria-expanded="tecnicoAberto ? 'true' : 'false'"
          aria-controls="ajustes-tecnico"
          data-abrir-tecnico
          @click="tecnicoAberto = !tecnicoAberto"
        >
          <span class="flex flex-col flex-1 gap-1">
            <span class="text-base font-semibold text-n-slate-12">
              {{ $t(`${P}.TECNICO.TITULO`) }}
            </span>
            <span class="text-sm font-normal text-n-slate-11 text-pretty">
              {{ $t(`${P}.TECNICO.FRASE`) }}
            </span>
          </span>
          <span
            class="i-lucide-chevron-down size-5 shrink-0 text-n-slate-11 transition-transform motion-reduce:transition-none"
            :class="{ 'rotate-180': tecnicoAberto }"
            aria-hidden="true"
          />
        </button>
      </h3>
      <div
        v-show="tecnicoAberto"
        id="ajustes-tecnico"
        class="flex flex-col gap-6 px-6 pb-6"
        data-tecnico
      >
        <fieldset
          :disabled="travaDoTecnico"
          class="flex flex-col min-w-0 gap-6 p-0 m-0 border-0"
        >
          <template v-if="ajustes.apiDeSempre">
            <div class="flex flex-col gap-1.5" data-endereco-da-api>
              <label
                for="ajustes-endereco-da-api"
                class="text-sm font-medium text-n-slate-12"
              >
                {{ $t(`${P}.TECNICO.ENDERECO_DA_API`) }}
              </label>
              <div class="flex flex-col gap-2 sm:flex-row">
                <input
                  id="ajustes-endereco-da-api"
                  v-model="enderecoDaApi"
                  type="url"
                  inputmode="url"
                  :readonly="!podeIntegracoes"
                  :class="[CAMPO, enderecoInvalido ? '!ring-n-ruby-9' : '']"
                  :aria-invalid="enderecoInvalido ? 'true' : undefined"
                  :placeholder="
                    $t(
                      'INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_WEBHOOK_URL.PLACEHOLDER'
                    )
                  "
                  @input="endereco.editou"
                />
                <button
                  v-if="podeIntegracoes"
                  type="button"
                  :class="BOTAO_PRINCIPAL"
                  class="shrink-0"
                  :disabled="
                    !enderecoMudou ||
                    enderecoInvalido ||
                    endereco.estado === 'salvando'
                  "
                  data-salvar-endereco
                  @click="salvarEndereco"
                >
                  {{ $t(`${P}.TECNICO.SALVAR_ENDERECO`) }}
                </button>
              </div>
              <p v-if="enderecoInvalido" class="m-0 text-sm text-n-ruby-11">
                {{
                  $t('INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_WEBHOOK_URL.ERROR')
                }}
              </p>
              <p v-if="!podeIntegracoes" class="m-0 text-sm text-n-slate-11">
                {{
                  $t(
                    'INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_WEBHOOK_URL.ONLY_INTEGRATIONS'
                  )
                }}
              </p>
              <SalvoComDesfazer
                v-if="podeIntegracoes"
                :estado="endereco.estado"
                :pode-desfazer="false"
                :falhas="endereco.falhas"
                :caixa="inbox"
                @tentar="salvarEndereco"
              />
            </div>
            <div
              v-if="inbox.secret"
              class="flex flex-col gap-1.5"
              data-segredo-da-api
            >
              <p class="m-0 text-sm font-medium text-n-slate-12">
                {{ $t(`${P}.TECNICO.CODIGO_SECRETO`) }}
              </p>
              <AccessToken
                :value="inbox.secret"
                :show-reset-button="podeSegredos"
                @on-copy="copiarSegredo"
                @on-reset="trocarSegredo"
              />
            </div>
          </template>
          <dl v-if="conta" class="flex flex-col gap-2 m-0" data-conta-ligada>
            <dt class="text-sm font-medium text-n-slate-12">
              {{ $t(`${P}.TECNICO.${conta.tipo}.ROTULO`) }}
            </dt>
            <dd
              class="flex min-w-0 gap-3 m-0"
              :class="
                quemELigou || conta.tipo === 'TELEGRAM'
                  ? 'items-start'
                  : 'items-center'
              "
            >
              <LogoDoCanal :caixa="inbox" pequeno />
              <span class="flex flex-col min-w-0 gap-0.5">
                <span
                  class="text-base font-medium break-words text-n-slate-12"
                  data-conta
                >
                  {{ conta.conta }}
                </span>
                <span
                  v-if="quemELigou"
                  class="text-sm break-words text-n-slate-11 text-pretty"
                  data-quem-ligou
                >
                  {{ quemELigou }}
                </span>
                <span
                  v-if="conta.tipo === 'TELEGRAM'"
                  class="mt-1 text-sm text-n-slate-11 text-pretty"
                >
                  {{ $t(`${P}.TECNICO.TELEGRAM.CODIGO_GUARDADO`) }}
                </span>
              </span>
            </dd>
          </dl>
          <p
            v-if="codigosSoDoAdministrador"
            class="flex items-start gap-2 m-0 text-sm text-n-slate-11"
            data-codigos-so-do-administrador
          >
            <span
              class="i-lucide-lock size-4 shrink-0 mt-0.5"
              aria-hidden="true"
            />
            {{ $t(`${P}.TECNICO.SO_ADMINISTRADOR`) }}
          </p>
          <slot name="tecnico" />
        </fieldset>
      </div>
    </section>

    <!-- Apagar o canal: no fim, discreto -->
    <div
      v-if="podeMudar"
      ref="cartaoDeApagar"
      class="flex flex-col gap-1 sm:flex-row sm:flex-wrap sm:items-center sm:gap-x-4"
      :class="
        destacarApagar
          ? 'p-4 rounded-2xl ring-2 ring-inset ring-n-ruby-7 bg-n-ruby-2'
          : 'px-2 pt-2'
      "
      data-cartao="apagar"
    >
      <p
        v-if="destacarApagar"
        data-apagar-mesmo-numero
        class="w-full m-0 mb-1 text-base font-semibold text-n-slate-12"
      >
        {{ $t(`${P}.APAGAR.MESMO_NUMERO`) }}
      </p>
      <button
        type="button"
        class="inline-flex items-center self-start gap-2 px-2 -mx-2 text-sm font-semibold rounded-lg min-h-11 text-n-ruby-11 hover:bg-n-ruby-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-ruby-9"
        data-apagar-canal
        @click="pedirParaApagar"
      >
        <span class="i-lucide-trash-2 size-4" aria-hidden="true" />
        {{ $t(`${P}.APAGAR.BOTAO`) }}
      </button>
      <p class="m-0 text-sm text-n-slate-11">
        {{ $t(`${P}.APAGAR.FRASE`) }}
      </p>
      <ApagarCanalDialog ref="janelaDeApagar" @apagou="apagou" />
    </div>
  </div>
</template>
