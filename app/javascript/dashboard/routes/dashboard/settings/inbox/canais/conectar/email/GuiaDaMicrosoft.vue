<script setup>
// #3793 PR 5 — o guia da chave da Microsoft: registrar o app, copiar os dois códigos, criar o segredo e, uma vez só, a
// aprovação do administrador para a empresa (a própria pessoa abre agora, ou manda o link pronto a quem administra). Os
// erros que a Microsoft devolve no login (?passo=me…) caem aqui, cada um com o conserto. Os nomes dos botões do Entra
// seguem o esboço e ainda serão conferidos na conta de teste (#3793). A chave salva e nunca usada passa pela conferida
// (mc) antes do login.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { addMonths, format } from 'date-fns';
import EmailOauthAppAPI from 'dashboard/api/channel/emailOauthApp';
import Input from 'dashboard/components-next/input/Input.vue';
import ChoiceSelect from 'dashboard/components-next/choice-select/ChoiceSelect.vue';
import AvisoDaJornada from '../AvisoDaJornada.vue';
import BotaoDaJornada from '../BotaoDaJornada.vue';
import AjudaDoEmail from './AjudaDoEmail.vue';
import AvisoDaTroca from './AvisoDaTroca.vue';
import BotaoDeEntrar from './BotaoDeEntrar.vue';
import EscolhaDeQuem from './EscolhaDeQuem.vue';
import PassoDoGuia from './PassoDoGuia.vue';
import PedidoPronto from './PedidoPronto.vue';
import { useContextoDoEmail } from './contexto';
import {
  MESES_DO_SEGREDO,
  PASSOS_DA_MICROSOFT,
  dominioDo,
  linkDaMicrosoft,
  pareceGuid,
} from './emailDaJornada';

const props = defineProps({
  passo: { type: String, required: true },
});

const { t } = useI18n();
const ctx = useContextoDoEmail();
const email = computed(() => ctx.email.value);
const valores = computed(() => ({
  app: ctx.app.value,
  marca: ctx.marca.value,
  email: email.value,
  dominio: dominioDo(email.value),
}));
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const tm = (chave, extra = {}) =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`CONECTAR_EMAIL.${chave}`, { ...valores.value, ...extra });
const rotulo = computed(() => t('CONECTAR_EMAIL.GUIA.CHAVE_DA_MICROSOFT'));
const semPermissao = computed(() => ctx.chave.value.estado === 'sem_permissao');
const ir = destino => ctx.ir(destino);

// Os dois códigos do passo 2 ficam aqui enquanto a pessoa vai ao passo 3 (no F5, voltam os já salvos na conta).
const clientId = ref(ctx.chave.value.clientId || '');
const tenantId = ref(ctx.chave.value.tenantId || '');
watch(
  () => ctx.chave.value,
  chave => {
    if (!clientId.value) clientId.value = chave.clientId || '';
    if (!tenantId.value) tenantId.value = chave.tenantId || '';
  }
);
const tentouOs2 = ref(false);
const idErrado = computed(
  () =>
    tentouOs2.value &&
    clientId.value.trim() !== '' &&
    !pareceGuid(clientId.value)
);
const diretorioErrado = computed(
  () =>
    tentouOs2.value &&
    tenantId.value.trim() !== '' &&
    !pareceGuid(tenantId.value)
);
const iguais = computed(
  () =>
    tentouOs2.value &&
    pareceGuid(clientId.value) &&
    clientId.value.trim().toLowerCase() === tenantId.value.trim().toLowerCase()
);
const faltaOs2 = computed(
  () => tentouOs2.value && (!clientId.value.trim() || !tenantId.value.trim())
);
const seguirDos2 = () => {
  tentouOs2.value = true;
  if (faltaOs2.value || idErrado.value || diretorioErrado.value || iguais.value)
    return;
  ir('m3');
};
// No passo 3 sem os códigos (outra aba), o passo 2 aparece de novo.
const temOs2 = computed(
  () => pareceGuid(clientId.value) && pareceGuid(tenantId.value)
);

// O segredo (passo 3). O prazo mais longo vem escolhido: o aviso de vencer chega 30 dias antes.
const segredo = ref('');
const meses = ref(String(MESES_DO_SEGREDO[0]));
const opcoesDePrazo = computed(() =>
  MESES_DO_SEGREDO.map(n => ({
    value: String(n),
    label: t('INBOX_MGMT.OAUTH_CREDENTIALS.SECRET_EXPIRY_MONTHS', { meses: n }),
  }))
);
// O prazo vem no mais longo, como o passo manda escolher: fica recolhido, e só quem escolheu outro abre a escolha.
const mudarPrazo = ref(false);
const prazoEscolhido = computed(
  () => opcoesDePrazo.value.find(opcao => opcao.value === meses.value)?.label
);
const tentouOSegredo = ref(false);
const faltaSegredo = computed(
  () => tentouOSegredo.value && !segredo.value.trim()
);
const pareceId = computed(
  () => segredo.value.trim() !== '' && pareceGuid(segredo.value)
);
const salvando = ref(false);
const naoSalvou = ref('');
const salvar = async () => {
  tentouOSegredo.value = true;
  if (salvando.value || faltaSegredo.value || pareceId.value) return;
  salvando.value = true;
  naoSalvou.value = '';
  try {
    await EmailOauthAppAPI.update('microsoft', {
      clientId: clientId.value.trim(),
      clientSecret: segredo.value.trim(),
      tenantId: tenantId.value.trim(),
      segredoVenceEm: format(
        addMonths(new Date(), Number(meses.value)),
        'yyyy-MM-dd'
      ),
      segredoVenceEstimado: false,
    });
    ctx.salvouAChave({
      clientId: clientId.value.trim(),
      tenantId: tenantId.value.trim(),
    });
    ir('m4');
  } catch (error) {
    naoSalvou.value =
      error?.response?.status === 403 ? 'sem_permissao' : 'falhou';
  } finally {
    salvando.value = false;
  }
};

const appId = computed(() =>
  pareceGuid(clientId.value) ? clientId.value.trim() : ''
);
const itensDoPasso = computed(() => {
  const callback = ctx.chave.value.callback;
  switch (props.passo) {
    case 'm1':
      return [
        {
          texto: tm('M1.A'),
          link: { href: linkDaMicrosoft('registrar'), rotulo: tm('M1.ABRIR') },
        },
        { texto: tm('M1.B') },
        { texto: tm('M1.C') },
        { texto: tm('M1.D') },
        { texto: tm('M1.E'), copiar: callback },
      ];
    case 'm3':
    case 'me1':
      return [
        {
          texto: tm('M3.A'),
          link: {
            href: linkDaMicrosoft('segredos', appId.value),
            rotulo: tm('M3.ABRIR'),
          },
        },
        { texto: tm('M3.B') },
        { texto: tm('M3.C') },
      ];
    case 'mc':
      return [
        {
          texto: tm('MC.A'),
          link: {
            href: linkDaMicrosoft(
              'autenticacao',
              pareceGuid(ctx.chave.value.clientId)
                ? ctx.chave.value.clientId
                : ''
            ),
            rotulo: tm('MC.ABRIR'),
          },
          copiar: ctx.chave.value.clientId,
        },
        ctx.chave.value.tenantId
          ? { texto: tm('MC.B'), copiar: ctx.chave.value.tenantId }
          : { texto: tm('MC.B_SEM') },
      ];
    case 'me3':
      return [
        {
          texto: tm('ME3.A'),
          link: {
            href: linkDaMicrosoft('autenticacao', appId.value),
            rotulo: tm('ME3.ABRIR'),
          },
        },
        { texto: tm('ME3.B'), copiar: callback },
      ];
    default:
      return [];
  }
});
const resumo = computed(() =>
  [1, 2, 3, 4].map(n => ({ texto: tm(`M0.RESUMO.P${n}`) }))
);

// A aprovação (m4): a própria pessoa abre agora; para outra, o link pronto.
const quem = ref('');
const linkPronto = ref('');
const preparando = ref(false);
const linkFalhou = ref(false);
const prepararLink = async () => {
  preparando.value = true;
  linkFalhou.value = false;
  try {
    linkPronto.value = await ctx.linkDaAprovacao();
  } catch {
    linkFalhou.value = true;
  } finally {
    preparando.value = false;
  }
};
watch(quem, escolha => {
  if (escolha === 'outra' && !linkPronto.value) prepararLink();
});
const pedido = computed(() => tm('M4.PEDIDO', { link: linkPronto.value }));
// Na prévia, o link longo não quebra a tela em quatro linhas: quem copia ou manda leva o link inteiro.
const previaDoPedido = computed(() =>
  tm('M4.PEDIDO', { link: tm('M4.LINK_NA_PREVIA') })
);
</script>

<template>
  <AvisoDaJornada
    v-if="
      semPermissao && ['m0', 'm2', 'm3', 'me1', 'me2', 'mc'].includes(passo)
    "
    data-sem-permissao
    alerta
    :titulo="$t('CONECTAR_EMAIL.GUIA.SEM_PERMISSAO.TITULO')"
    :texto="
      $t('CONECTAR_EMAIL.GUIA.SEM_PERMISSAO.TEXTO', {
        doProvedor: $t('CONECTAR_EMAIL.GUIA.SEM_PERMISSAO.DA_MICROSOFT'),
        quem: ctx.quemAdministra.value,
      })
    "
  >
    <template #acoes>
      <AjudaDoEmail motivo="CHAVE" :email="email" :passo="rotulo" />
    </template>
  </AvisoDaJornada>

  <PassoDoGuia
    v-else-if="passo === 'm0'"
    :rotulo="rotulo"
    :titulo="tm('M0.TITULO')"
    :texto="tm('M0.TEXTO')"
    :itens="resumo"
    marcadores
    :feito="$t('CONECTAR_EMAIL.GUIA.COMECAR')"
    :email="email"
    @feito="ir('m1')"
  >
    <template #antes>
      <AvisoDaTroca />
    </template>
    <template #rodape>
      <p
        class="flex flex-wrap items-center m-0 text-base gap-x-2 text-n-slate-11"
      >
        <span class="inline-flex items-center gap-2">
          <span class="i-lucide-sparkles size-4 shrink-0" aria-hidden="true" />
          {{ $t('CONECTAR_EMAIL.GUIA.COM_IA') }}
        </span>
        <button
          type="button"
          data-com-ia
          class="px-1 text-base font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          @click="ir('x0')"
        >
          {{ $t('CONECTAR_EMAIL.GUIA.COM_IA_LINK') }}
        </button>
      </p>
    </template>
  </PassoDoGuia>

  <PassoDoGuia
    v-else-if="passo === 'm1'"
    :rotulo="rotulo"
    :n="1"
    :total="PASSOS_DA_MICROSOFT.length + 1"
    :titulo="tm('M1.TITULO')"
    :itens="itensDoPasso"
    :feito="$t('CONECTAR_EMAIL.GUIA.FEITO')"
    anterior
    :email="email"
    @feito="ir('m2')"
    @anterior="ir('m0')"
  >
    <p
      class="flex flex-wrap items-center m-0 text-base gap-x-2 text-n-slate-11"
    >
      {{ tm('M1.NAO_DEIXOU') }}
      <button
        type="button"
        data-nao-deixou
        class="px-1 text-base font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        @click="ir('me4')"
      >
        {{ tm('M1.VER_O_QUE_FAZER') }}
      </button>
    </p>
  </PassoDoGuia>

  <PassoDoGuia
    v-else-if="
      passo === 'm2' ||
      passo === 'me2' ||
      (['m3', 'me1'].includes(passo) && !temOs2)
    "
    :rotulo="rotulo"
    :n="2"
    :total="PASSOS_DA_MICROSOFT.length + 1"
    :titulo="tm('M2.TITULO')"
    :texto="tm('M2.TEXTO')"
    anterior
    motivo-da-ajuda="CHAVE"
    :email="email"
    @anterior="ir('m1')"
  >
    <AvisoDaJornada
      v-if="passo === 'me2'"
      data-me2
      alerta
      tom="rubi"
      :titulo="tm('ME2.TITULO')"
      :texto="tm('ME2.TEXTO')"
    />
    <form
      novalidate
      class="flex flex-col gap-4"
      data-dois-codigos
      @submit.prevent="seguirDos2"
    >
      <Input
        v-model="clientId"
        data-campo="client-id"
        custom-input-class="!h-12 !text-base font-mono"
        wrap-message
        class="[&>p]:!text-sm"
        :label="tm('M2.ID')"
        :message="idErrado ? tm('M2.ERRADO') : tm('M2.FORMATO')"
        :message-type="idErrado ? 'error' : 'info'"
      />
      <Input
        v-model="tenantId"
        data-campo="tenant-id"
        custom-input-class="!h-12 !text-base font-mono"
        wrap-message
        class="[&>p]:!text-sm"
        :label="tm('M2.DIRETORIO')"
        :message="diretorioErrado ? tm('M2.ERRADO') : tm('M2.FORMATO')"
        :message-type="diretorioErrado ? 'error' : 'info'"
      />
      <p
        v-if="iguais || faltaOs2"
        role="alert"
        class="m-0 text-base font-semibold text-n-ruby-11"
      >
        {{ iguais ? tm('M2.IGUAIS') : tm('M2.FALTA') }}
      </p>
      <div class="flex flex-col sm:flex-row">
        <BotaoDaJornada
          data-seguir
          tipo="submit"
          seta
          :rotulo="$t('CONECTAR_EMAIL.GUIA.FEITO')"
        />
      </div>
    </form>
  </PassoDoGuia>

  <PassoDoGuia
    v-else-if="passo === 'm3' || passo === 'me1'"
    :rotulo="rotulo"
    :n="3"
    :total="PASSOS_DA_MICROSOFT.length + 1"
    :titulo="tm('M3.TITULO')"
    :itens="itensDoPasso"
    anterior
    motivo-da-ajuda="CHAVE"
    :email="email"
    @anterior="ir('m2')"
  >
    <AvisoDaJornada
      v-if="passo === 'me1'"
      data-me1
      alerta
      tom="rubi"
      :titulo="tm('ME1.ERRO')"
    >
      <ul
        class="flex flex-col gap-1.5 p-0 m-0 list-none text-base text-n-slate-12"
      >
        <li class="flex gap-2">
          <span
            class="mt-2.5 rounded-full shrink-0 size-1.5 bg-n-slate-11"
            aria-hidden="true"
          /><span>{{ tm('ME1.CONFIRA_1') }}</span>
        </li>
        <li class="flex gap-2">
          <span
            class="mt-2.5 rounded-full shrink-0 size-1.5 bg-n-slate-11"
            aria-hidden="true"
          /><span>{{ tm('ME1.CONFIRA_2') }}</span>
        </li>
      </ul>
    </AvisoDaJornada>
    <form
      novalidate
      class="flex flex-col gap-4"
      data-colar-segredo
      @submit.prevent="salvar"
    >
      <Input
        v-model="segredo"
        data-campo="segredo"
        type="password"
        custom-input-class="!h-12 !text-base font-mono"
        wrap-message
        class="[&>p]:!text-sm"
        :label="tm('M3.SEGREDO')"
        :message="
          pareceId
            ? tm('M3.PARECE_ID')
            : faltaSegredo
              ? tm('M3.FALTA')
              : tm('M3.SEGREDO_DICA')
        "
        :message-type="pareceId || faltaSegredo ? 'error' : 'info'"
      />
      <p
        v-if="!mudarPrazo"
        data-prazo-escolhido
        class="flex flex-wrap items-center m-0 text-base gap-x-2 text-n-slate-11"
      >
        {{ tm('M3.PRAZO_ESCOLHIDO', { prazo: prazoEscolhido }) }}
        <button
          type="button"
          data-mudar-prazo
          class="px-1 text-base font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          @click="mudarPrazo = true"
        >
          {{ tm('M3.MUDAR') }}
        </button>
      </p>
      <div v-else class="flex flex-col gap-1.5">
        <p
          id="conectar-email-prazo"
          class="m-0 text-sm font-medium text-n-slate-12"
        >
          {{ tm('M3.PRAZO') }}
        </p>
        <ChoiceSelect
          v-model="meses"
          trigger-id="conectar-email-prazo-do-segredo"
          :aria-label="tm('M3.PRAZO')"
          :options="opcoesDePrazo"
        />
      </div>
      <AvisoDaJornada
        v-if="naoSalvou === 'sem_permissao'"
        alerta
        :titulo="$t('CONECTAR_EMAIL.GUIA.SEM_PERMISSAO.TITULO')"
        :texto="
          $t('CONECTAR_EMAIL.GUIA.SEM_PERMISSAO.TEXTO', {
            doProvedor: $t('CONECTAR_EMAIL.GUIA.SEM_PERMISSAO.DA_MICROSOFT'),
            quem: ctx.quemAdministra.value,
          })
        "
      />
      <AvisoDaJornada
        v-else-if="naoSalvou"
        alerta
        :titulo="$t('CONECTAR_EMAIL.GUIA.SALVAR_ERRO.TITULO')"
        :texto="$t('CONECTAR_EMAIL.GUIA.SALVAR_ERRO.TEXTO')"
      />
      <div class="flex flex-col sm:flex-row">
        <BotaoDaJornada
          data-salvar-chave
          tipo="submit"
          seta
          :carregando="salvando"
          :rotulo="tm('M3.SALVAR')"
        />
      </div>
    </form>
  </PassoDoGuia>

  <PassoDoGuia
    v-else-if="passo === 'm4'"
    :rotulo="rotulo"
    :no-computador="false"
    :n="PASSOS_DA_MICROSOFT.length + 1"
    :total="PASSOS_DA_MICROSOFT.length + 1"
    :titulo="tm('M4.TITULO')"
    :texto="tm('M4.TEXTO')"
    :itens="quem === 'eu' ? [{ texto: tm('M4.A') }, { texto: tm('M4.B') }] : []"
    :email="email"
    motivo-da-ajuda="LOGIN"
    :pergunta-da-ajuda="$t('CONECTAR_EMAIL.GUIA.TRAVOU')"
  >
    <template #antes>
      <EscolhaDeQuem
        v-model="quem"
        :pergunta="tm('M4.QUEM')"
        :opcoes="[
          {
            valor: 'eu',
            titulo: tm('M4.SOU_EU'),
            texto: tm('M4.SOU_EU_TEXTO'),
          },
          {
            valor: 'outra',
            titulo: tm('M4.OUTRA'),
            texto: tm('M4.OUTRA_TEXTO'),
          },
        ]"
      />
    </template>
    <BotaoDeEntrar
      v-if="quem === 'eu'"
      :rotulo="tm('M4.ABRIR')"
      :extra="{ aprovacao: true }"
    />
    <template v-else-if="quem === 'outra'">
      <AvisoDaJornada
        v-if="preparando"
        tom="azul"
        girando
        :titulo="tm('M4.PREPARANDO')"
      />
      <AvisoDaJornada
        v-else-if="linkFalhou"
        alerta
        :titulo="$t('CONECTAR_EMAIL.NAO_ABRIU.TITULO')"
        :texto="$t('CONECTAR_EMAIL.NAO_ABRIU.TEXTO')"
      >
        <template #acoes>
          <BotaoDaJornada
            icone="i-lucide-refresh-cw"
            :rotulo="$t('CONECTAR_EMAIL.ERRO_SENHA.TENTAR')"
            @click="prepararLink"
          />
        </template>
      </AvisoDaJornada>
      <PedidoPronto
        v-else-if="linkPronto"
        :texto="pedido"
        :previa="previaDoPedido"
      />
      <p class="m-0 text-base font-semibold text-n-slate-12">
        {{ tm('M4.DEPOIS') }}
      </p>
      <BotaoDeEntrar secundario />
    </template>
    <template #rodape>
      <div v-if="!quem" class="flex flex-wrap items-center gap-x-2">
        <p class="m-0 text-base text-n-slate-11">{{ tm('M4.JA_APROVOU') }}</p>
        <BotaoDeEntrar link />
      </div>
    </template>
  </PassoDoGuia>

  <PassoDoGuia
    v-else-if="passo === 'aprovado'"
    :rotulo="rotulo"
    :no-computador="false"
    :titulo="tm('APROVADO.TITULO')"
    :texto="tm('APROVADO.TEXTO')"
    :email="email"
    motivo-da-ajuda="LOGIN"
    :pergunta-da-ajuda="$t('CONECTAR_EMAIL.GUIA.TRAVOU')"
  >
    <template v-if="email">
      <p class="m-0 text-base font-semibold break-words text-n-slate-12">
        {{ tm('APROVADO.ENTRE_COM') }}
      </p>
      <BotaoDeEntrar />
    </template>
    <div v-else class="flex flex-col sm:flex-row">
      <BotaoDaJornada
        seta
        :rotulo="$t('CONECTAR_EMAIL.PERGUNTA.CONTINUAR')"
        @click="ir('')"
      />
    </div>
  </PassoDoGuia>

  <PassoDoGuia
    v-else-if="passo === 'mc' && ctx.chave.value.configurada"
    :rotulo="rotulo"
    :titulo="tm('MC.TITULO')"
    :texto="tm('MC.TEXTO')"
    :itens="itensDoPasso"
    :email="email"
    motivo-da-ajuda="CHAVE"
  >
    <div data-conferir class="flex flex-col gap-3 pt-2">
      <p class="m-0 text-base font-semibold text-n-slate-12">
        {{ $t('CONECTAR_EMAIL.CONFERIR.TUDO_CERTO') }}
      </p>
      <BotaoDeEntrar :rotulo="$t('CONECTAR_EMAIL.CONFERIR.USAR')" />
    </div>
    <div class="flex flex-col gap-3 p-4 rounded-2xl bg-n-alpha-1">
      <div class="flex flex-col gap-1">
        <p class="m-0 text-base font-semibold text-n-slate-12">
          {{ $t('CONECTAR_EMAIL.CONFERIR.NAO_ACHOU') }}
        </p>
        <p class="m-0 text-base text-n-slate-11">
          {{ $t('CONECTAR_EMAIL.CONFERIR.NAO_ACHOU_TEXTO') }}
        </p>
      </div>
      <div class="flex flex-col sm:flex-row">
        <BotaoDaJornada
          data-criar-chave
          secundario
          seta
          icone="i-lucide-key-round"
          :rotulo="$t('CONECTAR_EMAIL.CONFERIR.CRIAR')"
          @click="ir('m0')"
        />
      </div>
    </div>
  </PassoDoGuia>

  <PassoDoGuia
    v-else-if="passo === 'me3'"
    :pergunta-da-ajuda="$t('CONECTAR_EMAIL.GUIA.TRAVOU')"
    :rotulo="rotulo"
    :titulo="tm('ME3.TITULO')"
    :itens="itensDoPasso"
    :email="email"
    motivo-da-ajuda="LOGIN"
  >
    <p class="m-0 text-base font-semibold text-n-slate-12">
      {{ tm('ME3.SALVOU') }}
    </p>
    <BotaoDeEntrar />
  </PassoDoGuia>

  <PassoDoGuia
    v-else-if="passo === 'me4' || passo === 'me5'"
    :rotulo="rotulo"
    :titulo="tm(passo === 'me4' ? 'ME4.TITULO' : 'ME5.TITULO')"
    :texto="tm(passo === 'me4' ? 'ME4.TEXTO' : 'ME5.TEXTO')"
    :email="email"
    sem-ajuda
  >
    <div class="flex flex-col gap-2 sm:flex-row sm:flex-wrap">
      <BotaoDaJornada
        v-if="passo === 'me5'"
        seta
        :rotulo="tm('ME5.CRIAR')"
        @click="ir('m1')"
      />
      <AjudaDoEmail
        :principal="passo === 'me4'"
        motivo="CHAVE"
        :email="email"
        :passo="tm(passo === 'me4' ? 'ME4.TITULO' : 'ME5.TITULO')"
        :erro="String($route.query.erro || '')"
      />
    </div>
  </PassoDoGuia>

  <PassoDoGuia v-else :rotulo="rotulo" :titulo="tm('M0.TITULO')" :email="email">
    <div class="flex flex-col sm:flex-row">
      <BotaoDaJornada
        seta
        :rotulo="$t('CONECTAR_EMAIL.GUIA.COMECAR')"
        @click="ir('m0')"
      />
    </div>
  </PassoDoGuia>
</template>
