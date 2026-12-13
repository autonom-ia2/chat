<script setup>
import { computed, nextTick, ref, useId, watch } from 'vue';
import { I18nT, useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import AgenteGaveta from '../AgenteGaveta.vue';
import AgenteBotao from '../AgenteBotao.vue';
import AgenteErro from '../AgenteErro.vue';
import EscolhaMarcar from '../EscolhaMarcar.vue';
import EscolhaRadio from '../EscolhaRadio.vue';
import SotaqueDaVoz from './SotaqueDaVoz.vue';
import FaltaParaAtender from './FaltaParaAtender.vue';
import LinhaDoResumo from './LinhaDoResumo.vue';
import { usePermissoesDaJornada } from '../../composables/usePermissoesDaJornada';
import { recusaDoServidor } from '../../composables/useDadosDoAtendimento';
import { useBranding } from 'shared/composables/useBranding';
import { ehContratado } from '../../utils/pagina';
import {
  MAX_SAUDACAO,
  MAX_TOQUES,
  MIN_TOQUES,
  REGRA_PADRAO,
  SEGUNDOS_POR_TOQUE,
  fraseDaRegra,
  maxDeToques,
  regraParaEditar,
  toquesValidos,
  useCaminhosDasLigacoes,
  useSalvarLigacoes,
} from '../../composables/useLigacoesDoAgente';

// #3530 — a gaveta "Como {nome} atende ligações" (abre no "Alterar" e no "Ativar ligações" da linha). Grava em
// `config.calls`: inbound, answer { business_hours: never|now|after_rings, outside: never|now, rings }, greeting.
// - Sem chave "atende ligações: Sim/Não": as escolhas de horário dizem tudo. "Não atende" no horário e fora dele
//   grava `inbound: false` (a regra que nunca atende); a regra antiga gravada com `inbound: false` abre assim.
// - Primeira vez (sem regra gravada): tudo já vem marcado com o padrão, e o botão diz "Ativar ligações".
// - Caixa sem horário da equipe: uma regra só, "Quando tocar", que vale a qualquer hora.
// - Sem a chave da conta: dá para deixar tudo pronto; o administrador salva e vai direto colocar a chave (volta
//   sozinho para cá depois).
// - A voz não se escolhe aqui: sai de "Nome e jeito de falar" (config.voice). "Fazer ligações" entra com a etapa 5.
//   #3622: a voz escolhida pela pessoa (`agente.voz.origem` 'pessoa') não "combina com o nome": a frase diz que foi ela.
//   "Mudar conversando", na frase da voz, é link (como na nota da gaveta Foto e nome) quando a pessoa pode usá-lo; sem
//   ele, a frase não fala em mudar a voz.
// - #3606 C1: "Depois da ligação, mandar no WhatsApp o que ficou combinado" (`escreve_depois`), desligada por padrão
//   (decisão do Rodrigo: opção do dono, não para todo mundo). Só aparece quando o agente atende alguma ligação, no fim
//   (depois do que vale durante a ligação), junto da nota do cadeado. Fora dela, sempre valem: mandar por escrito
//   quando o cliente pede na ligação e responder no fim o que ele escreveu.
// - #3662: o sotaque da voz (SotaqueDaVoz), logo abaixo da voz, só no GPT-Live (a lista `sotaques` vem do servidor só
//   com a flag `agente_voz_live`). Sem a lista, o sotaque gravado volta para o servidor como estava.
// - #3642: o contratado sem a instrução de voz dele ainda não atende (`pronta: false`): o quadro do topo diz que a
//   plataforma prepara e que a pessoa não precisa fazer nada; as frases que mandariam testar ou diriam que já atende
//   ganham a variante _PREPARANDO. Faltando também a chave, um quadro só, o da chave, com o texto que soma os dois.
// - #3759: o contratado só atende com a instrução de voz dele, que cota na ligação com as ferramentas do modelo
//   (Voz::Ferramentas::DoModelo); sem ela, não atende (`pronta: false`, acima). Por isso a gaveta não diz que ele não cota.
//   "Depois da ligação", para ele, só chama o cliente quando a ligação cai: o combinado não vai por escrito
//   (Voz::DepoisDaLigacao#combinado_por_escrito), porque a cotação e o resumo já foram por escrito durante ela.
//   Sem o nome da corretora, a instrução de voz nem se monta (Contratados::DadosIncompletos) e ele não atende: o quadro
//   do topo diz que falta o nome; atendendo, o Salvar grava e leva ao campo (como o "Salvar e colocar a chave").
// - #3845: o resumo vem primeiro. "Quando um cliente ligar" diz, em frases, quando atende, o que fala ao atender, a voz,
//   o que faz depois e o que faz se pedirem uma pessoa. Cada frase tem o seu "Mudar", que abre só aquela escolha logo
//   abaixo dela (a frase acompanha cada mudança). Sem atender ligação nenhuma, o resumo é uma frase só.
//   O motivo de o contratado ainda não atender vem do servidor (`falta`: 'corretora' ou 'preparo'). Faltando a corretora
//   e a chave, a lista "Falta para {nome} atender" (FaltaParaAtender), uma linha por item. Sem a corretora, o Salvar
//   avisa que ficou guardado antes de abrir o campo do nome; "Não atende" em tudo tem o aviso dele e o "Voltar a
//   atender". Nada mudou (e não é a primeira vez): o rodapé só tem "Fechar", e o caminho até a chave ou ao nome fica no
//   botão do quadro. Algo mudado não sai pelo X, Esc nem clique fora: o rodapé diz para salvar ou cancelar. Um selo no
//   topo do resumo diz o estado (atendendo, ainda não, parado agora, não atende).
//   A saudação sugerida não se grava: com o texto igual à sugestão, `greeting` vai vazio e a ligação fala o padrão do
//   momento (Waha::Ligacoes::Ia::TextoDaSaudacao). Assim, a sugestão sem a corretora vira a com a corretora sozinha
//   quando a pessoa escreve o nome.
// Recusa do servidor ou falha de rede: o aviso no rodapé, com "Tentar de novo"; nada mudou.
const props = defineProps({
  agente: { type: Object, required: true },
  nome: { type: String, required: true },
  ligacoes: { type: Object, required: true },
  podeMudar: { type: Boolean, default: false },
});

const emit = defineEmits(['fechar', 'mudar', 'corretora']);

const { t } = useI18n();
const router = useRouter();
const NS = 'AGENTS.JORNADA.PAGINA.LIGACOES.GAVETA';
const base = `ligacoes-${useId()}`;
const { podeColocarChave, podeEscolherQuemRecebe } = usePermissoesDaJornada();
const { colocarChave } = useCaminhosDasLigacoes();
const { salvando, salvar: gravar } = useSalvarLigacoes();

const inicial = regraParaEditar(props.ligacoes);
const primeiraVez = !props.ligacoes.regra;
const canal = props.ligacoes.canal?.nome || '';
const comHorario = !!props.ligacoes.canal?.com_horario;
const semChave = !props.ligacoes.chave_propria;
// #3642: o contratado sem a instrução de voz dele ainda não atende; a regra fica salva e vale quando ela ficar pronta.
const preparando = props.ligacoes.pronta === false;
// #3759: sem o nome da corretora, a instrução de voz nem se monta (Contratados::DadosIncompletos): quem resolve é a
// pessoa, em "Nome e jeito de falar". Os textos dizem isso no lugar de "a plataforma está preparando".
const ondeFicaACorretora = computed(() =>
  t('AGENTS.JORNADA.PAGINA.BLOCO_JEITO.TITULO')
);
const { installationName } = useBranding();
// O que muda no contratado: na ligação ele cota (a frase do topo diz isso) e "Depois da ligação" só chama o cliente
// quando a ligação cai.
const doContratado = chave =>
  ehContratado(props.agente) ? `${chave}_CONTRATADO` : chave;

const noHorario = ref(
  inicial.inbound ? inicial.answer.business_hours : 'never'
);
const fora = ref(inicial.inbound ? inicial.answer.outside : 'never');
// Atende alguma ligação: a caixa sem horário da equipe só tem a regra "Quando tocar".
const atender = computed(
  () => noHorario.value !== 'never' || (comHorario && fora.value !== 'never')
);
// #3759: na caixa da API oficial, no máximo o teto da porta (a Meta derruba a ligação que toca demais).
const maxToques = computed(() => maxDeToques(props.ligacoes));
const toques = ref(toquesValidos(inicial.answer.rings, maxToques.value));
// A pessoa mexeu no contador: vale o que ela escolheu, mesmo igual ao teto.
const mexeuNosToques = ref(false);
const mudarToques = valor => {
  mexeuNosToques.value = true;
  toques.value = toquesValidos(valor, maxToques.value);
};
// A saudação sugerida diz o nome da empresa (a conta), não o da caixa ("WhatsApp Vendas Centro"). O agente contratado
// fala em nome da corretora dele (#3759). Vazia ou igual a uma sugestão, a gaveta mostra a sugestão de agora (#3845).
const { currentAccount } = useAccount();
// Sem o nome da corretora, o contratado não fala empresa nenhuma: nunca a conta (Waha::Ligacoes::Ia::TextoDaSaudacao).
// A gaveta diz como pôr o nome, com o toque que abre o campo; com algo mudado aqui, só o caminho, sem o toque.
const semCorretora = props.ligacoes.falta === 'corretora';
// Todo agente atende como se atende telefone ("Corretora Exemplo, Bia falando."): o contratado com a corretora, o comum
// com a conta (#3759). A empresa é a da abertura: a conta que chega depois não muda a sugestão nem acende o "mudou".
const empresa = props.agente.contratado
  ? props.agente.contratado.nome_corretora?.trim()
  : currentAccount.value?.name;
const sugestao = (opcoes = {}) =>
  empresa
    ? t(`${NS}.SAUDACAO_PADRAO`, { nome: props.nome, empresa }, opcoes)
    : t(`${NS}.SAUDACAO_SEM_EMPRESA`, { nome: props.nome }, opcoes);
// As sugestões de antes, gravadas por quem salvou sem mexer, não são saudação própria: a antiga com a conta
// (SAUDACAO_ANTIGA, "Oi! Aqui é Ana, de <conta>") e a sem empresa (SAUDACAO_SEM_EMPRESA). A ligação fala o padrão no lugar
// delas (Waha::Ligacoes::Ia::TextoDaSaudacao), e a gaveta mostra o mesmo. Só o texto exato, nos dois idiomas do painel,
// como na ligação: o texto escrito à mão continua valendo.
const espacosUnicos = texto =>
  (texto || '').trim().split(' ').filter(Boolean).join(' ');
const sugestoesDeAntes = () => {
  const conta = currentAccount.value?.name;
  return ['pt_BR', 'en'].flatMap(locale => [
    t(`${NS}.SAUDACAO_SEM_EMPRESA`, { nome: props.nome }, { locale }),
    ...(conta
      ? [
          t(
            `${NS}.SAUDACAO_ANTIGA`,
            { nome: props.nome, empresa: conta },
            { locale }
          ),
        ]
      : []),
  ]);
};
const gravada = espacosUnicos(inicial.greeting);
const saudacao = ref(
  !gravada || sugestoesDeAntes().map(espacosUnicos).includes(gravada)
    ? sugestao()
    : inicial.greeting
);
// Igual à sugestão de agora em português (o padrão que o servidor fala, TextoDaSaudacao::PADRAO): grava vazio, e a
// ligação acompanha a sugestão (com a corretora, quando ela chegar). A sugestão em inglês grava o texto: vazio, a
// ligação falaria o padrão em português.
const saudacaoParaGravar = () => {
  const texto = saudacao.value.trim();
  return espacosUnicos(texto) === espacosUnicos(sugestao({ locale: 'pt_BR' }))
    ? ''
    : texto;
};
const escreveDepois = ref(inicial.escreve_depois === true);
const ESCREVE = 'escreve';
const marcadosDepois = computed({
  get: () => (escreveDepois.value ? [ESCREVE] : []),
  set: valores => {
    escreveDepois.value = valores.includes(ESCREVE);
  },
});
const opcoesDepois = computed(() => [
  {
    valor: ESCREVE,
    titulo: t(`${NS}.${doContratado('ESCREVE_DEPOIS_TITULO')}`),
    texto: t(`${NS}.${doContratado('ESCREVE_DEPOIS_TEXTO')}`, {
      nome: props.nome,
    }),
  },
]);
const falhou = ref(false);
// A recusa do servidor tem o motivo dela no título: a garantia não manda conferir a internet.
const recusou = ref(false);
const tituloDoErro = ref('');
const sotaques = props.ligacoes.sotaques || null;
const modoDoSotaque = ref(inicial.sotaque.modo);
// Sotaque gravado que saiu do catálogo não volta marcado: "Escolher" pede um da lista de novo.
const gravado = inicial.sotaque.escolhido || null;
const sotaqueEscolhido = ref(
  sotaques && !sotaques.includes(gravado) ? null : gravado
);
const faltaSotaque = ref(false);
const campoDoSotaque = ref(null);
// O aviso de falta é do último Salvar: trocar de modo o apaga.
watch(modoDoSotaque, () => {
  faltaSotaque.value = false;
});

const opcoesNoHorario = computed(() => [
  {
    valor: 'never',
    titulo: t(`${NS}.NEVER_TITULO`),
    texto: t(`${NS}.NEVER_TEXTO`),
  },
  {
    valor: 'now',
    titulo: t(`${NS}.NOW_TITULO`),
    texto: t(`${NS}.NOW_TEXTO`, { nome: props.nome }),
  },
  {
    valor: 'after_rings',
    titulo: t(`${NS}.AFTER_RINGS_TITULO`),
    texto: t(`${NS}.AFTER_RINGS_TEXTO`, {
      toques: toques.value,
      segundos: toques.value * SEGUNDOS_POR_TOQUE,
    }),
  },
]);
const opcoesFora = computed(() => [
  {
    valor: 'never',
    titulo: t(`${NS}.NEVER_TITULO`),
    texto: t(`${NS}.FORA_NEVER_TEXTO`),
  },
  {
    valor: 'now',
    titulo: t(`${NS}.NOW_TITULO`),
    texto: t(`${NS}.FORA_NOW_TEXTO`, { nome: props.nome }),
  },
]);

const voz = computed(() => {
  if (props.ligacoes.voz === 'masculina') return 'VOZ_MASCULINA';
  if (props.ligacoes.voz === 'feminina') return 'VOZ_FEMININA';
  return null;
});
// Sem Mudar conversando (agente manual, contratado ou da cotação), a frase não manda tocar num botão que não existe.
const textoDaVoz = computed(() => {
  let chave = 'VOZ_TEXTO';
  if (!voz.value) chave = 'VOZ_A_ESCOLHER_TEXTO';
  else if (props.agente.voz?.origem === 'pessoa') chave = 'VOZ_TEXTO_ESCOLHIDA';
  const comAcao = props.podeMudar ? chave : `${chave}_SEM_ACAO`;
  // Em preparo, ligar para ouvir só tocaria para a equipe: a frase diz quando vai dar.
  return preparando ? `${comAcao}_PREPARANDO` : comAcao;
});
const linkQuemRecebe = computed(
  () => router.resolve({ name: 'crm_handoff_settings_index' }).href
);

// O quadro da chave, quando também falta o preparo da plataforma. Faltando o nome da corretora, a lista dos dois.
const sufixoDaChave = preparando ? '_PREPARANDO' : '';

const avisoDeSalvo = () => {
  if (primeiraVez && atender.value) {
    // Sem a chave da conta (a equipe não pode colocá-la), ainda não atende: não dizer que já atende.
    if (semChave)
      return t(
        `${NS}.${preparando ? 'SALVO_ATIVADO_SEM_CHAVE_PREPARANDO' : 'SALVO_ATIVADO_SEM_CHAVE'}`,
        { nome: props.nome, installationName: installationName.value }
      );
    // Agente parado no topo da página: a regra está salva, mas a ligação ainda toca só para a equipe.
    if (props.ligacoes.atende === false)
      return t(`${NS}.SALVO_ATIVADO_AGENTE_PARADO`, { nome: props.nome });
    // A voz do contratado ainda não está pronta (#3642): a regra vale quando ela ficar.
    if (preparando)
      return t(`${NS}.SALVO_ATIVADO_PREPARANDO`, {
        nome: props.nome,
        canal,
        installationName: installationName.value,
      });
    return t(`${NS}.SALVO_ATIVADO`, { nome: props.nome, canal });
  }
  // "Não atende" em tudo: nada de "jeito novo de atender".
  if (!atender.value) return t(`${NS}.SALVO_NAO_ATENDE`, { nome: props.nome });
  return t(`${NS}.${preparando ? 'SALVO_PREPARANDO' : 'SALVO'}`, {
    nome: props.nome,
  });
};

// "Escolher" sem sotaque só chega aqui na voz masculina (a feminina pergunta qual antes), com o gravado fora do
// catálogo: grava o padrão, que é o que ela fala, em vez de mandar uma regra que o servidor recusa.
const modoParaGravar = () =>
  modoDoSotaque.value === 'escolher' && !sotaqueEscolhido.value
    ? 'padrao'
    : modoDoSotaque.value;

const regra = () => ({
  ...inicial,
  inbound: atender.value,
  answer: {
    // Caixa sem horário da equipe: vale só o `business_hours` (a qualquer hora); o `outside` fica como estava.
    business_hours: noHorario.value,
    outside: fora.value,
    // Contador intocado na caixa oficial (teto de 3): grava os toques de antes, que valem nas outras caixas.
    rings:
      !mexeuNosToques.value && maxToques.value < MAX_TOQUES
        ? (inicial.answer.rings ?? toques.value)
        : toques.value,
  },
  escreve_depois: escreveDepois.value,
  greeting: saudacaoParaGravar(),
  ...(sotaques && {
    sotaque: {
      modo: modoParaGravar(),
      ...(sotaqueEscolhido.value && { escolhido: sotaqueEscolhido.value }),
    },
  }),
});

// O que a pessoa mudou desde que abriu a gaveta: o toque que leva a outra gaveta não pode jogar isso fora. O modo do
// sotaque entra como está na tela: "Escolher" sem sotaque marcado grava o padrão, mas o Salvar tem de pedir qual.
const naTela = () => JSON.stringify([regra(), modoDoSotaque.value]);
const naAbertura = naTela();
const mudou = computed(() => naTela() !== naAbertura);

// Há o que salvar: a primeira vez (a ativação) ou algo mudado. Sem isso, o rodapé só tem "Fechar" e o caminho até a
// chave ou ao nome da corretora fica no botão do próprio quadro (#3845).
const pendente = computed(() => primeiraVez || mudou.value);
// "Não atende" no horário e fora dele: não há o que ativar nem chave para ir buscar, só Salvar.
const vaiParaAChave = computed(
  () => semChave && podeColocarChave.value && atender.value && pendente.value
);
// Sem o nome da corretora, o Salvar grava e leva ao campo do nome: trocar de gaveta antes de salvar jogaria fora a
// ativação (#3759). A chave, quando falta e a pessoa pode colocá-la, vem antes.
const vaiParaACorretora = computed(
  () => semCorretora && atender.value && !vaiParaAChave.value && pendente.value
);
const iconeSalvar = computed(() => {
  if (vaiParaAChave.value) return 'i-lucide-key-round';
  return vaiParaACorretora.value ? 'i-lucide-pencil' : '';
});
const rotuloSalvar = computed(() => {
  if (vaiParaAChave.value) return t(`${NS}.SALVAR_E_CHAVE`);
  if (vaiParaACorretora.value) return t(`${NS}.SALVAR_E_CORRETORA`);
  return t(`${NS}.${primeiraVez && atender.value ? 'ATIVAR' : 'SALVAR'}`);
});
// Algo mudado não sai pelo X, pelo Esc nem pelo clique fora: o rodapé diz como salvar ou deixar como estava.
// Bloqueado, o aviso do rodapé ganha cor e é anunciado: o X não fica mudo.
const tentouFechar = ref(false);
const podeFechar = () => {
  if (!salvando.value && !mudou.value) return true;
  tentouFechar.value = true;
  return false;
};
// Desfeita a mudança, o aviso do rodapé volta ao tom calmo.
watch(mudou, agora => {
  if (!agora) tentouFechar.value = false;
});
// Faltam a corretora e a chave: a lista dos dois. O botão que troca de gaveta só aparece quando nada se perde.
const faltaTudo = computed(() => semCorretora && semChave && atender.value);
const corretoraNaLista = computed(() =>
  pendente.value ? 'depois' : 'escrever'
);
const chaveDaLista = computed(() => {
  if (!podeColocarChave.value) return 'equipe';
  return pendente.value ? 'depois' : 'colocar';
});

// #3845: o estado no topo do resumo, como o selo da lista de canais: atende, ainda não, parado agora ou não atende.
// O selo lê a regra gravada (como a gaveta abriu), não as escolhas da tela: mudança sem salvar não vale ainda.
const atendiaAoAbrir =
  inicial.inbound &&
  (inicial.answer.business_hours !== 'never' ||
    (comHorario && inicial.answer.outside !== 'never'));
// Voltou a atender e ainda não salvou: o subtítulo fala do depois, como o selo "Falta salvar".
const subtituloDoResumo = computed(() => {
  if (preparando) return 'ATENDER_TEXTO_PREPARANDO';
  if (mudou.value && !atendiaAoAbrir) return 'ATENDER_TEXTO_DEPOIS_DE_SALVAR';
  return doContratado('ATENDER_TEXTO');
});
const estadoDoResumo = computed(() => {
  if (primeiraVez) return 'AINDA_NAO';
  if (!atendiaAoAbrir) return 'NAO_ATENDE';
  if (preparando || semChave) return 'AINDA_NAO';
  if (
    props.ligacoes.atende === false ||
    props.ligacoes.parada ||
    (props.ligacoes.porta_fora && props.ligacoes.canal?.oficial)
  )
    return 'PARADO';
  return 'ATENDE';
});
const SELO = {
  ATENDE: { tom: 'bg-n-teal-3', ponto: 'bg-n-teal-9' },
  AINDA_NAO: { tom: 'bg-n-amber-3', ponto: 'bg-n-amber-9' },
  PARADO: { tom: 'bg-n-amber-3', ponto: 'bg-n-amber-9' },
  NAO_ATENDE: { tom: 'bg-n-slate-3', ponto: 'bg-n-slate-9' },
};

// "Não atende" em tudo: um toque volta às escolhas de antes (ou às da primeira vez, se antes também não atendia).
const voltarAAtender = () => {
  const antes = props.ligacoes.regra?.answer;
  const atendia =
    antes && (antes.business_hours !== 'never' || antes.outside !== 'never');
  const { answer } = atendia ? { answer: antes } : REGRA_PADRAO;
  noHorario.value = answer.business_hours;
  fora.value = answer.outside;
  if (!comHorario && noHorario.value === 'never')
    noHorario.value = REGRA_PADRAO.answer.business_hours;
};

// #3845: cada frase do resumo tem o seu "Mudar", que abre só aquela escolha (uma por vez).
const aberta = ref(null);
const alternar = parte => {
  aberta.value = aberta.value === parte ? null : parte;
};
const NS_LINHA = 'AGENTS.JORNADA.PAGINA.LIGACOES';
const resumoQuando = computed(() =>
  atender.value
    ? fraseDaRegra(t, NS_LINHA, { canal: props.ligacoes.canal, regra: regra() })
    : t(`${NS}.RESUMO.NAO_ATENDE`)
);
// Saudação apagada ou igual à sugestão: a ligação fala a sugestão. Sem a corretora, uma nota diz que o nome entra nela.
const saudacaoSugerida = computed(
  () => espacosUnicos(saudacao.value) === espacosUnicos(sugestao())
);
const resumoSaudacao = computed(() => saudacao.value.trim() || sugestao());
const resumoVoz = computed(() => {
  const qual = t(`${NS}.RESUMO.${voz.value || 'VOZ_A_ESCOLHER'}`, {
    nome: props.nome,
  });
  if (!sotaques) return qual;
  let sotaque = t(`${NS}.RESUMO.SOTAQUE_PADRAO`);
  if (props.ligacoes.voz !== 'masculina' && modoDoSotaque.value === 'ddd')
    sotaque = t(`${NS}.RESUMO.SOTAQUE_DDD`);
  else if (
    props.ligacoes.voz !== 'masculina' &&
    modoDoSotaque.value === 'escolher' &&
    sotaqueEscolhido.value
  )
    sotaque = t(`${NS}.RESUMO.SOTAQUE_ESCOLHIDO`, {
      sotaque: t(
        `${NS}.SOTAQUE.LISTA.${sotaqueEscolhido.value.toUpperCase()}.NOME`
      ),
    });
  return `${qual}, ${sotaque}`;
});
// A voz em si se muda em "Nome e jeito de falar": sem o sotaque nem o "Mudar conversando", não há o que abrir.
const vozMuda = computed(() => !!sotaques || props.podeMudar);
const resumoDepois = computed(() =>
  escreveDepois.value
    ? t(`${NS}.${doContratado('ESCREVE_DEPOIS_TITULO')}`)
    : t(`${NS}.RESUMO.${doContratado('DEPOIS_NADA')}`)
);

// "Escolher o sotaque" sem sotaque marcado (voz feminina): pergunta qual, em vez de salvar.
const semSotaqueEscolhido = () =>
  atender.value &&
  !!sotaques &&
  props.ligacoes.voz !== 'masculina' &&
  modoDoSotaque.value === 'escolher' &&
  !sotaqueEscolhido.value;

const salvar = async () => {
  if (salvando.value) return;
  falhou.value = false;
  if (semSotaqueEscolhido()) {
    faltaSotaque.value = true;
    // A escolha pode estar recolhida atrás do resumo: abre antes de levar o foco.
    aberta.value = 'voz';
    await nextTick();
    campoDoSotaque.value?.focarLista();
    return;
  }
  try {
    await gravar(props.agente, regra());
    if (vaiParaAChave.value) {
      colocarChave(props.nome);
      return;
    }
    if (vaiParaACorretora.value) {
      // Antes de abrir outra gaveta, a pessoa sabe que o que escolheu aqui não se perdeu.
      useAlert(t(`${NS}.SALVO_E_CORRETORA`, { nome: props.nome }));
      emit('corretora');
      return;
    }
    useAlert(avisoDeSalvo());
    emit('fechar');
  } catch (falha) {
    const recusa = recusaDoServidor(falha)?.mensagem;
    recusou.value = !!recusa;
    tituloDoErro.value = recusa || t(`${NS}.ERRO`);
    falhou.value = true;
  }
};

const CONTADOR =
  'grid rounded-xl place-items-center size-11 bg-n-solid-1 ring-1 ring-inset ring-n-slate-7 text-n-slate-12 hover:bg-n-slate-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11 disabled:opacity-50';
</script>

<template>
  <AgenteGaveta
    :titulo="t(`${NS}.TITULO`, { nome })"
    :pode-fechar="podeFechar"
    guarda-no-x
    @fechar="emit('fechar')"
  >
    <div class="flex flex-col gap-6">
      <FaltaParaAtender
        v-if="faltaTudo"
        :nome="nome"
        :corretora="corretoraNaLista"
        :chave="chaveDaLista"
        :destaque="!pendente"
        @escrever="emit('corretora')"
        @colocar="colocarChave(nome)"
      />
      <div
        v-else-if="semChave && atender"
        data-aviso-chave
        class="flex flex-col gap-2 p-4 text-sm rounded-2xl bg-n-amber-2 ring-1 ring-inset ring-n-amber-6 text-n-slate-12"
      >
        <p class="flex items-start gap-2 m-0 font-semibold">
          <span
            class="i-lucide-key-round size-4 mt-0.5 shrink-0 text-n-amber-11"
            aria-hidden="true"
          />
          {{
            t(
              `${NS_LINHA}.SEM_CHAVE.${podeColocarChave ? 'TITULO_ADMIN' : 'TITULO_EQUIPE'}`
            )
          }}
        </p>
        <p class="m-0 text-n-slate-11">
          {{
            t(
              `${NS}.${podeColocarChave ? 'SEM_CHAVE' : 'SEM_CHAVE_EQUIPE'}${sufixoDaChave}`,
              { nome, installationName }
            )
          }}
        </p>
        <AgenteBotao
          v-if="podeColocarChave && !pendente"
          data-ir-chave
          variante="contorno"
          icone="i-lucide-key-round"
          class="self-start max-sm:self-stretch"
          @click="colocarChave(nome)"
        >
          {{ t(`${NS_LINHA}.SEM_CHAVE.COLOCAR`) }}
        </AgenteBotao>
      </div>
      <div
        v-else-if="semCorretora"
        data-sem-corretora
        class="flex items-start gap-3 p-4 text-sm rounded-2xl bg-n-amber-2 ring-1 ring-inset ring-n-amber-6"
      >
        <span
          class="i-lucide-building-2 size-4 mt-0.5 shrink-0 text-n-amber-11"
          aria-hidden="true"
        />
        <div class="flex flex-col items-start gap-2">
          <p class="m-0 font-semibold text-n-slate-12">
            {{ t(`${NS_LINHA}.SEM_CORRETORA.TITULO`) }}
          </p>
          <p class="m-0 text-n-slate-11">
            {{ t(`${NS_LINHA}.SEM_CORRETORA.TEXTO`, { nome }) }}
          </p>
          <!-- Atendendo, o Salvar do rodapé grava e leva ao nome. Sem atender, o toque daqui; com algo mudado, só o
               caminho: trocar de gaveta jogaria fora o que mudou. -->
          <p
            v-if="pendente && !vaiParaACorretora"
            data-sem-corretora-depois
            class="m-0 text-n-slate-11"
          >
            {{ t(`${NS}.SEM_CORRETORA_DEPOIS`, { onde: ondeFicaACorretora }) }}
          </p>
          <AgenteBotao
            v-else-if="!pendente"
            data-ir-corretora
            variante="contorno"
            icone="i-lucide-pencil"
            @click="emit('corretora')"
          >
            {{ t(`${NS}.SEM_CORRETORA_ACAO`) }}
          </AgenteBotao>
        </div>
      </div>

      <section
        data-resumo
        class="flex flex-col gap-4 p-4 rounded-2xl bg-n-alpha-1 ring-1 ring-inset ring-n-weak"
        :aria-labelledby="`${base}-resumo`"
      >
        <div class="flex flex-col gap-1">
          <h3
            :id="`${base}-resumo`"
            class="m-0 text-base font-semibold text-n-slate-12"
          >
            {{ t(`${NS}.RESUMO.TITULO`, { canal }) }}
          </h3>
          <div class="flex flex-wrap items-center gap-2">
            <span
              data-estado-do-resumo
              :data-estado="estadoDoResumo"
              class="inline-flex items-center gap-1.5 px-2.5 py-0.5 my-1 text-xs font-medium rounded-full w-fit text-n-slate-12"
              :class="SELO[estadoDoResumo].tom"
            >
              <span
                class="rounded-full size-2"
                :class="SELO[estadoDoResumo].ponto"
                aria-hidden="true"
              />
              {{ t(`${NS}.RESUMO.ESTADO_${estadoDoResumo}`) }}
            </span>
            <!-- O selo diz o que está gravado; o que mudou aqui e ainda não foi salvo tem o selo dele. -->
            <span
              v-if="mudou"
              data-falta-salvar
              class="inline-flex items-center gap-1.5 px-2.5 py-0.5 my-1 text-xs font-medium rounded-full w-fit text-n-slate-12 bg-n-slate-3"
            >
              <span
                class="rounded-full size-2 bg-n-slate-9"
                aria-hidden="true"
              />
              {{ t(`${NS}.RESUMO.FALTA_SALVAR`) }}
            </span>
          </div>
          <!-- O preparo é da plataforma: uma frase no resumo, sem quadro (o selo já diz que ainda não atende). -->
          <p
            v-if="preparando && !semCorretora && !semChave"
            data-preparando
            class="m-0 text-sm text-n-slate-11"
          >
            {{ t(`${NS}.PREPARANDO_TEXTO`, { installationName }) }}
          </p>
          <p v-if="atender" class="m-0 text-sm text-n-slate-11">
            {{ t(`${NS}.${subtituloDoResumo}`, { nome, canal }) }}
          </p>
        </div>
        <ul class="flex flex-col m-0 p-0 list-none divide-y divide-n-weak">
          <LinhaDoResumo
            data-resumo-quando
            icone="i-lucide-phone-incoming"
            :titulo="t(`${NS}.RESUMO.QUANDO`)"
            :texto="resumoQuando"
            :aberta="aberta === 'quando'"
            @alternar="alternar('quando')"
          >
            <template v-if="!atender" #nota>
              <AgenteBotao
                data-voltar-a-atender
                variante="contorno"
                icone="i-lucide-phone-incoming"
                class="self-start mt-2 max-sm:self-stretch"
                @click="voltarAAtender"
              >
                {{ t(`${NS}.VOLTAR_A_ATENDER`) }}
              </AgenteBotao>
            </template>
            <div class="flex flex-col gap-2">
              <h4 class="m-0 text-sm font-semibold text-n-slate-12">
                {{ t(`${NS}.${comHorario ? 'NO_HORARIO' : 'QUANDO_TOCAR'}`) }}
              </h4>
              <p v-if="!comHorario" class="m-0 text-sm text-n-slate-11">
                {{ t(`${NS}.SEM_HORARIO_NOTA`) }}
              </p>
              <EscolhaRadio
                v-model="noHorario"
                :rotulo="
                  t(`${NS}.${comHorario ? 'NO_HORARIO' : 'QUANDO_TOCAR'}`)
                "
                :opcoes="opcoesNoHorario"
              >
                <template #depois-after_rings>
                  <div
                    v-if="noHorario === 'after_rings'"
                    data-toques
                    class="flex items-center gap-3 ps-4"
                  >
                    <span class="text-sm text-n-slate-12">
                      {{ t(`${NS}.QUANTOS_TOQUES`) }}
                    </span>
                    <button
                      type="button"
                      data-menos
                      :class="CONTADOR"
                      :disabled="toques <= MIN_TOQUES"
                      :aria-label="t(`${NS}.MENOS_UM`)"
                      @click="mudarToques(toques - 1)"
                    >
                      <span class="i-lucide-minus size-4" aria-hidden="true" />
                    </button>
                    <output
                      class="w-6 text-base font-semibold text-center tabular-nums text-n-slate-12"
                      aria-live="polite"
                    >
                      {{ toques }}
                    </output>
                    <button
                      type="button"
                      data-mais
                      :class="CONTADOR"
                      :disabled="toques >= maxToques"
                      :aria-label="t(`${NS}.MAIS_UM`)"
                      @click="mudarToques(toques + 1)"
                    >
                      <span class="i-lucide-plus size-4" aria-hidden="true" />
                    </button>
                  </div>
                  <p
                    v-if="noHorario === 'after_rings' && maxToques < MAX_TOQUES"
                    data-teto-de-toques
                    class="m-0 ps-4 text-sm text-n-slate-11"
                  >
                    {{ t(`${NS}.TETO_DE_TOQUES`, { nome, toques: maxToques }) }}
                  </p>
                </template>
              </EscolhaRadio>
            </div>
            <div v-if="comHorario" class="flex flex-col gap-2">
              <h4 class="m-0 text-sm font-semibold text-n-slate-12">
                {{ t(`${NS}.FORA`) }}
              </h4>
              <EscolhaRadio
                v-model="fora"
                :rotulo="t(`${NS}.FORA`)"
                :opcoes="opcoesFora"
              />
            </div>
          </LinhaDoResumo>

          <template v-if="atender">
            <LinhaDoResumo
              data-resumo-saudacao
              icone="i-lucide-message-circle"
              :titulo="t(`${NS}.RESUMO.SAUDACAO`)"
              :texto="
                t(`${NS}.RESUMO.SAUDACAO_TEXTO`, { saudacao: resumoSaudacao })
              "
              :aberta="aberta === 'saudacao'"
              @alternar="alternar('saudacao')"
            >
              <template v-if="saudacaoSugerida && semCorretora" #nota>
                <p data-nota-corretora class="m-0 text-sm text-n-amber-11">
                  {{ t(`${NS}.RESUMO.SAUDACAO_NOTA_CORRETORA`) }}
                </p>
              </template>
              <label
                :for="`${base}-saudacao`"
                class="text-sm font-semibold text-n-slate-12"
              >
                {{ t(`${NS}.SAUDACAO`, { nome }) }}
              </label>
              <textarea
                :id="`${base}-saudacao`"
                v-model="saudacao"
                data-saudacao
                rows="2"
                :maxlength="MAX_SAUDACAO"
                :placeholder="sugestao()"
                :aria-describedby="`${base}-saudacao-dica`"
                class="w-full px-3 py-2.5 text-base rounded-xl bg-n-solid-1 ring-1 ring-inset ring-n-slate-7 border-0 !mb-0 text-n-slate-12 resize-none"
              />
              <p
                v-if="saudacaoSugerida && semCorretora"
                class="m-0 text-sm text-n-amber-11"
              >
                {{ t(`${NS}.RESUMO.SAUDACAO_NOTA_CORRETORA`) }}
              </p>
              <p
                :id="`${base}-saudacao-dica`"
                class="m-0 text-sm text-n-slate-11"
              >
                {{ t(`${NS}.SAUDACAO_DICA`, { nome }) }}
              </p>
            </LinhaDoResumo>

            <LinhaDoResumo
              data-resumo-voz
              icone="i-lucide-audio-lines"
              :titulo="t(`${NS}.RESUMO.VOZ`)"
              :texto="resumoVoz"
              :muda="vozMuda"
              :aberta="aberta === 'voz'"
              @alternar="alternar('voz')"
            >
              <div data-voz class="flex flex-col gap-0.5">
                <p class="m-0 text-sm font-semibold text-n-slate-12">
                  {{ t(`${NS}.${voz || 'VOZ_A_ESCOLHER'}`) }}
                </p>
                <I18nT
                  :keypath="`${NS}.${textoDaVoz}`"
                  tag="p"
                  scope="global"
                  class="m-0 text-sm text-n-slate-11"
                >
                  <template #nome>{{ nome }}</template>
                  <template #canal>{{ canal }}</template>
                  <template v-if="podeMudar" #acao>
                    <!-- Mesmo link em linha da nota da gaveta Foto e nome: a área de toque de 44 px vem do ::after. -->
                    <button
                      data-ir-mudar
                      type="button"
                      class="relative inline p-0 font-semibold align-baseline rounded text-n-blue-11 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11 after:absolute after:inset-x-0 after:-inset-y-3"
                      @click="emit('mudar')"
                    >
                      {{ t(`${NS}.VOZ_ACAO`) }}
                    </button>
                  </template>
                </I18nT>
              </div>
              <SotaqueDaVoz
                v-if="sotaques"
                ref="campoDoSotaque"
                v-model:modo="modoDoSotaque"
                v-model:escolhido="sotaqueEscolhido"
                :nome="nome"
                :sotaques="sotaques"
                :masculina="ligacoes.voz === 'masculina'"
                :falta="faltaSotaque"
              />
            </LinhaDoResumo>

            <LinhaDoResumo
              data-resumo-depois
              icone="i-lucide-message-square-text"
              :titulo="t(`${NS}.DEPOIS_TITULO`)"
              :texto="resumoDepois"
              :aberta="aberta === 'depois'"
              @alternar="alternar('depois')"
            >
              <div data-escreve-depois class="flex flex-col gap-2">
                <EscolhaMarcar
                  v-model="marcadosDepois"
                  :rotulo="t(`${NS}.DEPOIS_ROTULO`, { nome })"
                  :descricao="`${base}-depois-dica`"
                  :opcoes="opcoesDepois"
                />
                <p
                  :id="`${base}-depois-dica`"
                  class="m-0 text-sm text-n-slate-11"
                >
                  {{ t(`${NS}.DEPOIS_DICA`, { nome }) }}
                </p>
              </div>
            </LinhaDoResumo>

            <LinhaDoResumo
              data-resumo-passar
              icone="i-lucide-user-round"
              :titulo="t(`${NS}.RESUMO.PASSAR`)"
              :texto="t(`${NS}.RESUMO.PASSAR_TEXTO`)"
              :muda="false"
            >
              <template v-if="podeEscolherQuemRecebe" #nota>
                <a
                  data-quem-recebe
                  :href="linkQuemRecebe"
                  target="_blank"
                  rel="noopener noreferrer"
                  class="inline-flex items-center gap-1 text-sm font-medium underline min-h-11 w-fit text-n-blue-11"
                >
                  {{ t(`${NS}.ESCOLHER_QUEM`) }}
                  <span
                    class="i-lucide-external-link size-4"
                    aria-hidden="true"
                  />
                </a>
              </template>
            </LinhaDoResumo>
          </template>
        </ul>
      </section>

      <div v-if="atender" class="flex flex-col gap-2">
        <p class="flex items-start gap-2 m-0 text-sm text-n-slate-11">
          <span
            class="i-lucide-lock size-4 mt-0.5 shrink-0"
            aria-hidden="true"
          />
          {{ t(`${NS}.PRIVACIDADE`) }}
        </p>
        <p class="flex items-start gap-2 m-0 text-sm text-n-slate-11">
          <span
            class="i-lucide-coins size-4 mt-0.5 shrink-0"
            aria-hidden="true"
          />
          {{ t(`${NS}.CUSTO`) }}
        </p>
      </div>
    </div>

    <template #rodape>
      <AgenteErro
        v-if="falhou"
        data-erro
        :titulo="tituloDoErro"
        :garantia="
          t(`${NS}.${recusou ? 'ERRO_GARANTIA_RECUSA' : 'ERRO_GARANTIA'}`)
        "
        :acao="t(`${NS}.TENTAR`)"
        :carregando="salvando"
        @acao="salvar"
      />
      <p
        v-if="mudou && !falhou"
        data-nao-salvo
        role="status"
        aria-live="polite"
        class="m-0 mb-3 text-sm"
        :class="
          tentouFechar ? 'font-medium text-n-amber-11' : 'text-n-slate-11'
        "
      >
        {{ t(`${NS}.NAO_SALVO`) }}
      </p>
      <div class="flex flex-col-reverse gap-2 sm:flex-row sm:justify-end">
        <AgenteBotao
          data-cancelar
          variante="contorno"
          tamanho="lg"
          class="max-sm:w-full"
          :desabilitado="salvando"
          @click="emit('fechar')"
        >
          {{ t(`${NS}.${pendente ? 'CANCELAR' : 'FECHAR'}`) }}
        </AgenteBotao>
        <AgenteBotao
          v-if="!falhou && pendente"
          data-salvar
          tamanho="lg"
          class="max-sm:w-full"
          :icone="iconeSalvar"
          :carregando="salvando"
          :rotulo-carregando="t(`${NS}.SALVANDO`)"
          @click="salvar"
        >
          {{ rotuloSalvar }}
        </AgenteBotao>
      </div>
    </template>
  </AgenteGaveta>
</template>
