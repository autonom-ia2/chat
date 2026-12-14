<script setup>
// #3793 PR 5 — a volta do login do Google ou da Microsoft sem o e-mail conectado. Cada motivo tem o seu texto e o
// caminho até o resultado: entrar de novo (quase sempre), a caixinha que faltou marcar, a conta certa, a aprovação do
// administrador, ou a equipe da plataforma quando só ela resolve (o e-mail que já atende em outra conta). Quem voltou
// pelo "voltar" do navegador vê "você voltou sem terminar" e, se o Google ou a Microsoft mostrou uma página de erro,
// toca no código que viu e cai no conserto dele. Com a chave que nunca conectou um e-mail, o mais provável é a chave
// (em teste no Google, de outra empresa): a lista de códigos vem primeiro e "Entrar de novo" fica de contorno.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import AvisoDaJornada from '../AvisoDaJornada.vue';
import BotaoDaJornada from '../BotaoDaJornada.vue';
import AjudaDoEmail from './AjudaDoEmail.vue';
import BotaoDeEntrar from './BotaoDeEntrar.vue';
import PedidoPronto from './PedidoPronto.vue';
import { useContextoDoEmail } from './contexto';
import { chaveSemUso, errosDaPaginaDoProvedor } from './emailDaJornada';

const props = defineProps({
  voltou: { type: Boolean, default: false },
  motivo: { type: String, default: 'falhou' },
  erro: { type: String, default: '' },
});

const { t } = useI18n();
const route = useRoute();
const ctx = useContextoDoEmail();
const microsoft = computed(() => ctx.provedor.value === 'microsoft');
const valores = computed(() => ({
  email: ctx.email.value,
  marca: ctx.marca.value,
  app: ctx.app.value,
  quem: ctx.quemAdministra.value,
}));
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const tl = chave => t(`CONECTAR_EMAIL.${chave}`, valores.value);

const CHAVES = {
  cancelado: 'LOGIN.CANCELADO',
  faltou_permissao: 'LOGIN.FALTOU_PERMISSAO',
  outra_conta: 'LOGIN.OUTRA_CONTA',
  expirou: 'LOGIN.EXPIROU',
  so_admin: 'LOGIN.SO_ADMIN',
  segredo_vencido: 'LOGIN.SEGREDO_VENCIDO',
  recusou_aprovacao: 'LOGIN.RECUSOU_APROVACAO',
  em_outra_conta: 'EM_OUTRA_CONTA',
  falhou: 'LOGIN.FALHOU',
};
const chave = computed(() => CHAVES[props.motivo] || CHAVES.falhou);
const titulo = computed(() => tl(`${chave.value}.TITULO`));
const texto = computed(() => {
  // No Gmail pessoal, a recusa costuma ser no aviso do app não verificado: o texto ensina a passar por ele.
  if (props.motivo === 'cancelado' && microsoft.value)
    return tl('LOGIN.CANCELADO.TEXTO_MICROSOFT');
  if (props.motivo === 'cancelado')
    return tl(
      ctx.gmailPessoal.value
        ? 'LOGIN.CANCELADO.TEXTO_GOOGLE_PESSOAL'
        : 'LOGIN.CANCELADO.TEXTO_GOOGLE'
    );
  return tl(`${chave.value}.TEXTO`);
});
// Entrar de novo resolve: a pessoa só precisa ir até o fim (ou marcar a caixinha, ou escolher a conta certa).
const entrarDeNovo = computed(() =>
  [
    'cancelado',
    'faltou_permissao',
    'outra_conta',
    'expirou',
    'falhou',
  ].includes(props.motivo)
);
// Nada aqui é culpa da pessoa: o aviso é âmbar, sem o vermelho de erro.
const tom = 'ambar';

const caixa = computed(() => Number(route.query.caixa) || null);
const caminhoDaCaixa = computed(() =>
  caixa.value
    ? {
        name: 'settings_inbox_show',
        params: { accountId: route.params.accountId, inboxId: caixa.value },
      }
    : {
        name: 'settings_inbox_list',
        params: { accountId: route.params.accountId },
      }
);

// As páginas de erro do Google e da Microsoft (o código que a pessoa viu lá).
const errosDaPagina = computed(() =>
  errosDaPaginaDoProvedor(ctx.provedor.value, ctx.gmailPessoal.value)
);
const daChave = computed(() =>
  chaveSemUso(ctx.chave.value, ctx.descoberta.value)
);
// Enquanto a chave não chegou, não se sabe qual botão é o principal: nenhum aparece, para um toque rápido não repetir
// o bloqueio.
const lendoAChave = computed(
  () =>
    !!ctx.provedor.value &&
    ['buscando', 'parada'].includes(ctx.chave.value.estado)
);
const irParaOErro = tela => ctx.ir(tela === 'aprovar' ? 'm4' : tela);
const lado = computed(() => (microsoft.value ? 'MICROSOFT' : 'GOOGLE'));
</script>

<template>
  <section
    data-erro-do-login
    :data-motivo="voltou ? 'voltou' : motivo"
    class="flex flex-col gap-6 p-5 shadow-sm rounded-3xl bg-n-solid-1 ring-1 ring-inset ring-n-weak sm:p-8"
  >
    <template v-if="voltou">
      <AvisoDaJornada
        alerta
        tom="azul"
        icone="i-lucide-undo-2"
        :titulo="tl('VOLTOU.AVISO')"
        :texto="
          tl(
            daChave ? `VOLTOU.AVISO_TEXTO_CHAVE_${lado}` : 'VOLTOU.AVISO_TEXTO'
          )
        "
      />
      <BotaoDeEntrar
        v-if="!daChave && !lendoAChave"
        :rotulo="tl('LOGIN.ENTRAR_DE_NOVO')"
      />
      <div
        class="flex flex-col gap-3"
        :class="daChave ? '' : 'pt-4 border-t border-n-weak'"
        data-erros-da-pagina
      >
        <p class="m-0 text-base font-semibold text-n-slate-12">
          {{ tl(`VOLTOU.ERRO_NA_PAGINA_${lado}`) }}
        </p>
        <p class="m-0 text-base text-n-slate-11">
          {{ tl(`VOLTOU.DICA_${lado}`) }}
        </p>
        <ul class="grid grid-cols-1 gap-2 p-0 m-0 list-none sm:grid-cols-2">
          <li v-for="item in errosDaPagina" :key="item.codigo">
            <button
              type="button"
              :data-codigo="item.codigo"
              class="flex flex-col items-start w-full gap-0.5 px-4 py-3 text-start transition min-h-14 rounded-2xl bg-n-alpha-1 ring-1 ring-inset ring-n-weak hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
              @click="irParaOErro(item.tela)"
            >
              <code class="font-mono text-sm text-n-slate-11">{{
                item.codigo
              }}</code>
              <span class="text-base font-semibold text-n-slate-12">{{
                tl(`VOLTOU.ERROS.${item.codigo}`)
              }}</span>
            </button>
          </li>
        </ul>
        <div
          v-if="daChave"
          data-nao-apareceu-erro
          class="flex flex-col gap-3 pt-4 border-t border-n-weak"
        >
          <p class="m-0 text-base text-n-slate-11">
            {{ tl('VOLTOU.SEM_ERRO') }}
          </p>
          <BotaoDeEntrar secundario :rotulo="tl('LOGIN.ENTRAR_DE_NOVO')" />
        </div>
        <div class="flex flex-col gap-1 sm:flex-row sm:items-center sm:gap-3">
          <span class="text-base text-n-slate-11">{{
            tl('VOLTOU.OUTRA_COISA')
          }}</span>
          <AjudaDoEmail
            discreto
            motivo="LOGIN"
            :email="ctx.email.value"
            :passo="tl('VOLTOU.TITULO')"
          />
        </div>
      </div>
    </template>

    <template v-else>
      <AvisoDaJornada alerta :tom="tom" :titulo="titulo" :texto="texto">
        <div
          v-if="motivo === 'faltou_permissao'"
          data-caixinha
          class="flex items-start gap-3 p-3 rounded-xl bg-n-solid-1 ring-1 ring-inset ring-n-weak"
        >
          <span
            class="grid shrink-0 rounded place-items-center size-5 bg-n-blue-9 mt-0.5"
            aria-hidden="true"
          >
            <span class="text-white i-lucide-check size-4" />
          </span>
          <span class="flex-1 text-base text-n-slate-12">{{
            tl('LOGIN.FALTOU_PERMISSAO.CAIXINHA')
          }}</span>
          <span
            class="px-2 py-0.5 text-xs font-semibold rounded-full bg-n-amber-4 text-n-amber-11"
          >
            {{ tl('LOGIN.FALTOU_PERMISSAO.MARQUE') }}
          </span>
        </div>
        <p
          v-if="motivo === 'faltou_permissao'"
          class="m-0 text-base text-n-slate-11"
        >
          {{ tl('LOGIN.FALTOU_PERMISSAO.CALMO') }}
        </p>
        <p
          v-if="motivo === 'em_outra_conta'"
          data-prazo-da-equipe
          class="m-0 text-base text-n-slate-12"
        >
          {{ $t('CONECTAR_EMAIL.PRAZO_DA_EQUIPE') }}
        </p>
        <PedidoPronto
          v-if="motivo === 'so_admin'"
          :texto="tl('LOGIN.SO_ADMIN.PEDIDO')"
        />
        <template v-if="motivo === 'em_outra_conta'" #acoes>
          <AjudaDoEmail
            principal
            motivo="EM_OUTRA_CONTA"
            :rotulo="tl('EM_OUTRA_CONTA.BOTAO')"
            :email="ctx.email.value"
            :passo="titulo"
            :erro="erro"
          />
          <button
            type="button"
            data-outro-email
            class="px-1 text-base font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            @click="ctx.outroEmail()"
          >
            {{ tl('EM_OUTRA_CONTA.OUTRO_EMAIL') }}
          </button>
        </template>
      </AvisoDaJornada>

      <BotaoDeEntrar v-if="entrarDeNovo" :rotulo="tl('LOGIN.ENTRAR_DE_NOVO')" />
      <div v-else-if="motivo === 'so_admin'" class="flex flex-col sm:flex-row">
        <BotaoDaJornada
          secundario
          seta
          :para="caminhoDaCaixa"
          :rotulo="tl('LOGIN.SO_ADMIN.VER')"
        />
      </div>
      <div
        v-else-if="motivo === 'segredo_vencido'"
        class="flex flex-col sm:flex-row"
      >
        <BotaoDaJornada
          seta
          icone="i-lucide-key-round"
          :rotulo="tl('LOGIN.SEGREDO_VENCIDO.BOTAO')"
          @click="ctx.ir('m3')"
        />
      </div>
      <div
        v-else-if="motivo === 'recusou_aprovacao'"
        class="flex flex-col sm:flex-row"
      >
        <BotaoDaJornada
          seta
          :rotulo="tl('LOGIN.RECUSOU_APROVACAO.BOTAO')"
          @click="ctx.ir('m4')"
        />
      </div>

      <AjudaDoEmail
        v-if="motivo !== 'em_outra_conta'"
        discreto
        motivo="LOGIN"
        :email="ctx.email.value"
        :passo="titulo"
        :erro="erro"
      />
    </template>
  </section>
</template>
