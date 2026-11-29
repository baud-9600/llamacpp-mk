PORTNAME=	typerelay
DISTVERSIONPREFIX=
DISTVERSION=	202611251
PORTREVISION=	1
CATEGORIES=	www

MAINTAINER=	opencode@users.noreply
COMMENT=	Express sync/API server for TypeRelay text expander
WWW=		https://typerelay.com/

LICENSE=	AGPL-3.0
LICENSE_FILE=	${WRKSRC}/LICENSE

ONLY_FOR_ARCHS=	amd64
ONLY_FOR_ARCHS_REASON=	server bundles are amd64

BUILD_DEPENDS=	npm-node24>0:www/npm-node24

USES=		nodejs:24,build npm:pnpm,build

USE_GITHUB=	yes
GH_ACCOUNT=	typerelay
GH_PROJECT=	typerelay
GH_TAGNAME=	${DISTVERSION}

NPM_VER=	12.18.0
NPM_PREFETCH=	no

USE_RC_SUBR=	typerelay

MAKE_ENV+=	EDITOR_OUTDIR=${PREFIX}/share/typerelay/editor

pre-build:
	cd ${WRKSRC} && ${SETENV} ${MAKE_ENV} HOME=${WRKDIR} \
		${NPM_CMDNAME} install --frozen-lockfile --filter @typerelay/server

do-build:
	cd ${WRKSRC}/apps/server && ${SETENV} ${MAKE_ENV} HOME=${WRKDIR} \
		${NPM_CMDNAME} run build

do-install:
	@${MKDIR} ${STAGEDIR}${PREFIX}/share/typerelay
	cd ${WRKSRC}/apps/server && ${PAX} -rw node_modules \
		${STAGEDIR}${PREFIX}/share/typerelay/node_modules
	@cd ${WRKSRC}/apps/server && ${PAX} -rw admin.js app.js rate_limit.js rate_limit_support.js scripts model services api ai config observability public \
		${STAGEDIR}${PREFIX}/share/typerelay
	@cd ${WRKSRC}/apps/server/public && ${PAX} -rw . ${STAGEDIR}${PREFIX}/share/typerelay/public

.include <bsd.port.mk>
