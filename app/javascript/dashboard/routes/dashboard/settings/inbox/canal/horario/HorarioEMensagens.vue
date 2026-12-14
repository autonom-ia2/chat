<script setup>
// #3669 (esboços 03, 19, 54, 63, 68, 73) — a parte "Horário e mensagens" do canal conectado. Junta a aba Horário, a
// saudação (que ficava em Configurações) e a pesquisa de satisfação (CSAT) em dois cartões: "Horário da equipe" e
// "Mensagens automáticas". Escolha (chave) salva na hora, com "Salvo · Desfazer"; texto e dias salvam no botão do
// cartão. Não deu para salvar: o aviso fica no cartão, o que a pessoa mudou continua na tela, com "Tentar de novo" e o
// pedido de ajuda à equipe. Quem só pode ver enxerga tudo, com as chaves travadas (o aviso com o nome de quem muda vem
// do cabeçalho da parte, AvisoSoVer).
// Sem a flag `horario_unico_caixa`, quem muda segue no WeeklyAvailability de sempre (com o fuso da caixa e a mensagem
// de fora do horário dentro dele). Quem só vê lê o mesmo horário no cartão da tela nova, e a mensagem de fora do
// horário no balão (#3790): a tela de sempre é um formulário (editor rico, seletores que vão para o body) e, travada,
// ficava ilegível no celular.
import { computed, nextTick, onMounted, onUnmounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { usePermissionGranted } from 'dashboard/composables/useCanManage';
import { useHorarioUnicoCaixa } from 'dashboard/composables/useHorarioUnicoCaixa';
import { rotuloDoFuso } from 'dashboard/helper/fusoDaConta';
import QuemAtendeAPI from 'dashboard/api/autonomia/quemAtende';
import { useAgenteIaPorCaixa } from 'dashboard/routes/dashboard/autonomia/agentes/composables/useAgenteIaPorCaixa';
import WeeklyAvailability from '../../components/WeeklyAvailability.vue';
import CartaoDoHorario from './CartaoDoHorario.vue';
import MensagemAutomatica from './MensagemAutomatica.vue';
import PesquisaDeSatisfacao from './PesquisaDeSatisfacao.vue';
import SalvoDesfazer from './SalvoDesfazer.vue';
import ErroAoSalvar from './ErroAoSalvar.vue';
import { fraseDoAgente } from './mensagensDoCanal';

const props = defineProps({
  inbox: { type: Object, required: true },
});

const { t } = useI18n();
const store = useStore();
const NS = 'HORARIO_DO_CANAL.PARTE';

// Como o servidor (InboxPolicy#update?): o administrador ou a função com inbox_manage. Agente comum só vê.
const podeMudar = usePermissionGranted('inbox_manage');
const papel = useMapGetter('getCurrentRole');
const { ligado: horarioUnico } = useHorarioUnicoCaixa();
const agenteIaPorCaixa = useAgenteIaPorCaixa();

// Com o horário único, o fuso que a caixa devolve já é o da conta.
const fuso = computed(() => rotuloDoFuso(props.inbox?.timezone));
// A tela de Configurações da conta (onde fica o fuso) é só do administrador.
const podeMudarFuso = computed(() => papel.value === 'administrator');

// A frase do agente de IA no cartão do horário: o "Quando atende" de quem atende primeiro (a leitura do Quem atende).
// Sem a leitura (conta sem a aba por caixa, agente de outro sistema, falha), o cartão fala só da equipe.
const agente = ref(null);
onMounted(async () => {
  if (!agenteIaPorCaixa.value) return;
  try {
    const { data } = await QuemAtendeAPI.daCaixa(props.inbox.id);
    const chave = fraseDoAgente(data?.quando_primeiro);
    if (chave && data.primeiro)
      agente.value = { chave, nome: data.primeiro.name };
  } catch {
    agente.value = null;
  }
});

// Salvar: um só caminho para as chaves, os dias e os textos. `antes` prepara os campos (o modelo da Meta vai antes);
// `desfazer` são os campos que voltam ao que era (null: só "Salvo").
const salvo = ref(null);
const erro = ref(null);
const desfazendo = ref(false);
// #3850: a frase de quando a pessoa volta do horário para a mensagem de fora do horário (ver voltarAFora).
const voltaDeFora = ref(null);

const gravar = campos =>
  store.dispatch('inboxes/updateInbox', {
    id: props.inbox.id,
    formData: false,
    ...campos,
  });

// `tipo` escolhe o texto do erro: chave (nada mudou), texto (o que a pessoa escreveu ficou na tela); quando a Meta
// recusa o modelo no `antes`, o erro diz isso.
const salvar = async (
  campos,
  { onde, desfazer = null, texto, antes, tipo = 'chave', aoSalvar }
) => {
  salvo.value = null;
  voltaDeFora.value = null;
  if (erro.value?.onde === onde) erro.value = { ...erro.value, tentando: true };
  let noModelo = Boolean(antes);
  try {
    const pedido = antes ? await antes() : campos;
    noModelo = false;
    await gravar(pedido);
    aoSalvar?.();
    if (erro.value?.onde === onde) erro.value = null;
    salvo.value = { onde, texto, desfazer };
    return true;
  } catch (falha) {
    // Só a recusa da Meta (422) diz "a Meta não aceitou"; internet ou servidor fora continuam com Tentar de novo.
    const recusouNaMeta = noModelo && falha?.response?.status === 422;
    erro.value = {
      onde,
      tipo: recusouNaMeta ? 'meta' : tipo,
      tentando: false,
      tentar: () =>
        salvar(campos, { onde, desfazer, texto, antes, tipo, aoSalvar }),
    };
    return false;
  }
};

const desfazer = async () => {
  if (!salvo.value?.desfazer) return;
  const { onde, desfazer: campos } = salvo.value;
  desfazendo.value = true;
  await salvar(campos, { onde, texto: 'DESFEITO' });
  desfazendo.value = false;
};
const tentar = () => erro.value?.tentar();
// O cartão do horário fechou (gravou, "Pronto" ou descartou): o erro de um pedido dele não vale mais.
const largarErroDoHorario = () => {
  if (['horario', 'dias'].includes(erro.value?.onde)) erro.value = null;
};

const daqui = onde => (salvo.value?.onde === onde ? salvo.value : null);
const erroDaqui = onde => erro.value?.onde === onde;

// Boas-vindas (a saudação de sempre: greeting_enabled e greeting_message).
const boasVindasPadrao = computed(() => t(`${NS}.BOAS_VINDAS.PADRAO`));
const alternarBoasVindas = novo =>
  salvar(
    {
      greeting_enabled: novo,
      ...(novo && !props.inbox.greeting_message
        ? { greeting_message: boasVindasPadrao.value }
        : {}),
    },
    {
      onde: 'boas-vindas',
      desfazer: { greeting_enabled: !novo },
      texto: novo ? 'LIGOU_BOAS_VINDAS' : 'DESLIGOU_BOAS_VINDAS',
    }
  );
const salvarBoasVindas = texto =>
  salvar(
    { greeting_message: texto },
    {
      onde: 'boas-vindas',
      desfazer: { greeting_message: props.inbox.greeting_message || '' },
      texto: 'SALVOU_TEXTO',
      tipo: 'texto',
    }
  );

// Quem só vê lê o horário e as mensagens, com ou sem a flag (#3790).
const comoNovo = computed(() => horarioUnico.value || !podeMudar.value);

// Fora do horário: vai quando o horário está ligado e há texto (out_of_office_message). Desligar apaga o texto no
// servidor; ele fica guardado aqui para voltar igual se a pessoa ligar de novo.
const foraPadrao = computed(() => t(`${NS}.FORA.PADRAO`));
const foraGuardado = ref('');
const horarioLigado = computed(() =>
  Boolean(props.inbox.working_hours_enabled)
);
const foraTexto = computed(() => props.inbox.out_of_office_message || '');
const foraLigada = computed(
  () => horarioLigado.value && Boolean(foraTexto.value.trim())
);
const alternarFora = novo => {
  if (!novo) foraGuardado.value = foraTexto.value;
  return salvar(
    {
      out_of_office_message: novo
        ? foraGuardado.value || foraTexto.value || foraPadrao.value
        : '',
    },
    {
      onde: 'fora',
      desfazer: { out_of_office_message: foraTexto.value },
      texto: novo ? 'LIGOU_FORA' : 'DESLIGOU_FORA',
    }
  );
};
const salvarFora = texto =>
  salvar(
    { out_of_office_message: texto },
    {
      onde: 'fora',
      desfazer: { out_of_office_message: foraTexto.value },
      texto: 'SALVOU_TEXTO',
      tipo: 'texto',
    }
  );
// A mensagem de fora do horário só vale com o horário ligado: o caminho leva ao cartão do horário, com os dias e o
// botão "Ligar com este horário" à vista, em vez de ligar um horário que a pessoa não viu.
// #3850: depois de gravar o horário, volta à mensagem de fora do horário (era por ela que a pessoa veio) e acende a
// linha por 2 s. Com o texto guardado, ela já volta valendo: o foco fica na linha, com "já está valendo" (um toque na
// chave a desligaria). Sem texto, o foco vai à chave: ligar continua sendo um toque dela.
const cartaoDoHorario = ref(null);
const linhaDeFora = ref(null);
const foraDestacada = ref(false);
let apagarFora = null;
const voltarAFora = async () => {
  await nextTick();
  const linha = linhaDeFora.value;
  linha?.scrollIntoView({ behavior: 'smooth', block: 'center' });
  voltaDeFora.value = foraLigada.value ? 'JA_VALE' : 'TOQUE_PARA_LIGAR';
  const alvo = foraLigada.value ? linha : linha?.querySelector('[data-chave]');
  alvo?.focus({ preventScroll: true });
  foraDestacada.value = true;
  clearTimeout(apagarFora);
  apagarFora = setTimeout(() => {
    foraDestacada.value = false;
  }, 2000);
};
onUnmounted(() => clearTimeout(apagarFora));
const fraseDaVolta = computed(() =>
  voltaDeFora.value && horarioLigado.value && !erroDaqui('fora')
    ? // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
      t(`${NS}.FORA.${voltaDeFora.value}`)
    : ''
);
const irAoHorario = () =>
  cartaoDoHorario.value?.irAoCartao({ depois: voltarAFora });
</script>

<template>
  <div class="flex flex-col gap-6" data-horario-e-mensagens>
    <CartaoDoHorario
      v-if="comoNovo"
      ref="cartaoDoHorario"
      :caixa="inbox"
      :pode-mudar="podeMudar"
      :fuso="fuso"
      :pode-mudar-fuso="podeMudarFuso && horarioUnico"
      :fuso-do-canal="!horarioUnico"
      :agente="agente"
      :salvar="salvar"
      :salvo="salvo"
      :erro="erro"
      :desfazendo="desfazendo"
      @desfazer="desfazer"
      @tentar="tentar"
      @largar-erro="largarErroDoHorario"
    />
    <section
      v-else
      class="py-6 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
      data-horario-de-sempre
    >
      <h3 class="m-0 mx-6 mb-4 text-lg font-semibold text-n-slate-12">
        {{ t(`${NS}.HORARIO.TITULO`) }}
      </h3>
      <WeeklyAvailability :inbox="inbox" />
    </section>

    <section
      class="flex flex-col gap-5 p-6 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
      data-mensagens-automaticas
    >
      <header class="flex flex-col gap-1">
        <h3 class="m-0 text-lg font-semibold text-n-slate-12">
          {{ t(`${NS}.MENSAGENS.TITULO`) }}
        </h3>
        <p class="m-0 text-sm text-n-slate-11">
          {{
            podeMudar
              ? t(`${NS}.MENSAGENS.FRASE`)
              : t(`${NS}.MENSAGENS.FRASE_SO_VER`)
          }}
        </p>
      </header>

      <div class="flex flex-col divide-y divide-n-weak">
        <div class="pb-6" data-boas-vindas>
          <MensagemAutomatica
            :titulo="t(`${NS}.BOAS_VINDAS.TITULO`)"
            icone="i-lucide-hand"
            :descricao="t(`${NS}.BOAS_VINDAS.QUANDO_VAI`)"
            :ligada="Boolean(inbox.greeting_enabled)"
            :texto="inbox.greeting_message || ''"
            :padrao="boasVindasPadrao"
            :pode-mudar="podeMudar"
            :salvar-texto="salvarBoasVindas"
            @alternar="alternarBoasVindas"
          >
            <template #aviso>
              <ErroAoSalvar
                v-if="erroDaqui('boas-vindas')"
                :caixa="inbox"
                :tipo="erro.tipo"
                :tentando="erro.tentando"
                @tentar="tentar"
              />
              <SalvoDesfazer
                v-else-if="daqui('boas-vindas')"
                :texto="t(`${NS}.SALVO.${salvo.texto}`)"
                :desfazendo="desfazendo"
                :pode-desfazer="Boolean(salvo.desfazer)"
                @desfazer="desfazer"
              />
            </template>
          </MensagemAutomatica>
        </div>

        <div v-if="comoNovo" class="py-6" data-fora-do-horario>
          <div
            ref="linhaDeFora"
            tabindex="-1"
            class="p-3 -m-3 transition-shadow rounded-xl focus:outline-none"
            :class="{ 'ring-2 ring-inset ring-n-blue-8': foraDestacada }"
            data-linha-de-fora
          >
            <MensagemAutomatica
              :titulo="t(`${NS}.FORA.TITULO`)"
              icone="i-lucide-moon"
              :descricao="t(`${NS}.FORA.QUANDO_VAI`)"
              :ligada="foraLigada"
              :texto="foraTexto || foraGuardado"
              :padrao="foraPadrao"
              :pode-mudar="podeMudar"
              :chave-travada="!horarioLigado"
              :maximo="10000"
              :salvar-texto="salvarFora"
              @alternar="alternarFora"
            >
              <template #aviso>
                <ErroAoSalvar
                  v-if="erroDaqui('fora')"
                  :caixa="inbox"
                  :tipo="erro.tipo"
                  :tentando="erro.tentando"
                  @tentar="tentar"
                />
                <SalvoDesfazer
                  v-else-if="daqui('fora')"
                  :texto="t(`${NS}.SALVO.${salvo.texto}`)"
                  :desfazendo="desfazendo"
                  :pode-desfazer="Boolean(salvo.desfazer)"
                  @desfazer="desfazer"
                />
                <p
                  v-if="!horarioLigado && !erroDaqui('fora')"
                  class="flex flex-wrap items-center m-0 text-sm gap-x-2 text-n-slate-11"
                  data-precisa-do-horario
                >
                  <span>{{ t(`${NS}.FORA.PRECISA_DO_HORARIO`) }}</span>
                  <button
                    v-if="podeMudar"
                    type="button"
                    data-ligar-horario
                    class="inline-flex items-center -mx-1 px-1 font-semibold underline rounded-md min-h-11 underline-offset-4 text-n-blue-11 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
                    @click="irAoHorario"
                  >
                    {{ t(`${NS}.FORA.LIGAR_HORARIO`) }}
                  </button>
                </p>
                <p
                  v-if="fraseDaVolta"
                  class="m-0 text-sm font-medium text-n-blue-11"
                  data-volta-de-fora
                >
                  {{ fraseDaVolta }}
                </p>
              </template>
            </MensagemAutomatica>
            <!-- Sempre na página: o leitor de tela anuncia quando o texto muda (fora do grid, sem abrir espaço). -->
            <p class="sr-only" role="status">{{ fraseDaVolta }}</p>
          </div>
        </div>

        <div class="pt-6" data-pesquisa-de-satisfacao>
          <PesquisaDeSatisfacao
            :caixa="inbox"
            :pode-mudar="podeMudar"
            :salvar="salvar"
          >
            <!-- O aviso de "ligar" manda tocar no botão do editor: cancelado o editor, a pesquisa ficou como estava e o
            aviso sai junto. -->
            <template #aviso="{ ligando }">
              <ErroAoSalvar
                v-if="
                  erroDaqui('pesquisa') && (erro.tipo !== 'ligar' || ligando)
                "
                :caixa="inbox"
                :tipo="erro.tipo"
                :tentando="erro.tentando"
                @tentar="tentar"
              />
              <SalvoDesfazer
                v-else-if="daqui('pesquisa')"
                :texto="t(`${NS}.SALVO.${salvo.texto}`)"
                :desfazendo="desfazendo"
                :pode-desfazer="Boolean(salvo.desfazer)"
                @desfazer="desfazer"
              />
            </template>
          </PesquisaDeSatisfacao>
        </div>
      </div>
    </section>
  </div>
</template>
